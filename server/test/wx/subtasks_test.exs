defmodule Wx.SubtasksTest do
  @moduledoc "Subtasks: their own objects under a to-do, synced per list like notes and comments."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{ListItems, Tasks, UUIDv7}
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Kitchen")
    share!(ann, list, bob, "commenter")
    task = task!(ann, list, "Tile the floor")
    {:ok, ann: ann, bob: bob, list: reload(list), task: task}
  end

  defp subtask!(user, task, title, position) do
    {:ok, %{object: object}} =
      Router.call("POST", "subtasks", %{"id" => UUIDv7.generate(), "task_id" => task.id, "title" => title, "position" => position}, user)

    object
  end

  test "create, tick and reorder over the API; the list's revisions list them", c do
    a = subtask!(c.ann, c.task, "Pick grout", "a0")
    b = subtask!(c.ann, c.task, "Buy spacers", "a1")
    assert a.list_id == c.list.id and a.completed == false

    {:ok, %{object: ticked}} = Router.call("PUT", "subtasks/#{a.id}", %{"revision" => a.revision, "completed" => true}, c.ann)
    assert ticked.completed and ticked.revision > a.revision

    {:ok, %{object: moved}} = Router.call("PUT", "subtasks/#{b.id}", %{"revision" => b.revision, "position" => "Zz"}, c.ann)
    assert moved.position == "Zz"

    {:ok, %{revisions: revisions}} = Router.call("GET", "subtasks/revisions", %{"list_id" => c.list.id}, c.bob)
    assert Enum.sort(Enum.map(revisions, & &1.id)) == Enum.sort([a.id, b.id])
    {:ok, %{objects: objects}} = Router.call("GET", "subtasks", %{"task_id" => c.task.id}, c.bob)
    assert length(objects) == 2
  end

  test "an edit bumps the list chain (not the to-do), like other list children", c do
    s = subtask!(c.ann, c.task, "Pick grout", "a0") |> then(&Repo.get!(Wx.Subtask, &1.id))
    watched = Enum.map([s, c.task, c.list, membership!(c.ann, c.list), membership!(c.bob, c.list), c.ann, c.bob, root!(c.ann), root!(c.bob)], &reload/1)
    [sub, _task | rest] = watched

    assert_bumped(watched, [sub | rest], fn ->
      {:ok, _} = ListItems.update(c.ann, :subtask, s.id, %{"revision" => s.revision, "completed" => true})
    end)
  end

  test "a stale write gets a conflict with the current subtask", c do
    s = subtask!(c.ann, c.task, "Pick grout", "a0")
    {:ok, _} = Router.call("PUT", "subtasks/#{s.id}", %{"revision" => s.revision, "title" => "Pick grey grout"}, c.ann)
    assert {:error, 409, %{current: current}} = Router.call("PUT", "subtasks/#{s.id}", %{"revision" => s.revision, "title" => "x"}, c.ann)
    assert current.title == "Pick grey grout"
  end

  test "commenters can't add or tick subtasks; titles and positions are checked", c do
    assert {:error, _, _} = Router.call("POST", "subtasks", %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "title" => "x", "position" => "a0"}, c.bob)
    s = subtask!(c.ann, c.task, "Pick grout", "a0")
    assert {:error, _, _} = Router.call("PUT", "subtasks/#{s.id}", %{"revision" => s.revision, "completed" => true}, c.bob)
    assert {:error, _, _} = Router.call("POST", "subtasks", %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "title" => "  ", "position" => "a0"}, c.ann)
    assert {:error, _, _} = Router.call("POST", "subtasks", %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "title" => "x", "position" => "a 0"}, c.ann)
  end

  test "subtasks move with their to-do, and completing the to-do leaves them as they are", c do
    s = subtask!(c.ann, c.task, "Pick grout", "a0")
    other = list!(c.ann, "Elsewhere")
    task = Repo.get!(Wx.Task, c.task.id)
    {:ok, _} = Tasks.update(c.ann, task.id, %{"revision" => task.revision, "list_id" => other.id})
    assert Repo.get!(Wx.Subtask, s.id).list_id == other.id

    task = Repo.get!(Wx.Task, c.task.id)
    {:ok, _} = Tasks.update(c.ann, task.id, %{"revision" => task.revision, "completed" => true})
    refute Repo.get!(Wx.Subtask, s.id).completed
  end

  test "history tells the story of a subtask", c do
    s = subtask!(c.ann, c.task, "Pick grout", "a0")
    {:ok, _} = Router.call("PUT", "subtasks/#{s.id}", %{"revision" => s.revision, "completed" => true}, c.ann)
    {:ok, entries} = Wx.History.for_task(c.ann, c.task.id)
    texts = Enum.map(entries, & &1.text)
    assert Enum.any?(texts, &(&1 =~ "created the subtask “Pick grout”")), inspect(texts)
    assert Enum.any?(texts, &(&1 =~ "completed the subtask “Pick grout”")), inspect(texts)
  end

  test "duplicating a list copies subtasks; the export includes them", c do
    subtask!(c.ann, c.task, "Pick grout", "a0")
    {:ok, %{object: %{id: copy_id}}} = Wx.Duplicate.list(c.ann, c.list.id, %{"id" => UUIDv7.generate()})
    copied = Repo.all(from s in Wx.Subtask, where: s.list_id == ^copy_id)
    assert Enum.map(copied, & &1.title) == ["Pick grout"]
    assert [%{title: "Pick grout"} | _] = Wx.Export.for_user(c.ann).subtasks
  end
end
