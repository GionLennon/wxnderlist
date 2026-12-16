defmodule Wx.ListItemsTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Files, ListItems, Tasks, UUIDv7}
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Groceries")
    share!(ann, list, bob, "commenter")
    task = task!(ann, list, "Milk")
    {:ok, ann: ann, bob: bob, list: reload(list), task: task}
  end

  defp note!(user, task, text \\ "hello") do
    {:ok, %{value: note}} =
      ListItems.create(user, :note, %{"id" => UUIDv7.generate(), "task_id" => task.id, "body" => Base.encode64(text), "plain_text" => text})

    note
  end

  test "a to-do's title is at most 255 characters; an older, longer one can still be completed", c do
    long = String.duplicate("é", 256)
    assert {:error, 422, %{fields: %{title: _}}} = Router.call("POST", "tasks", %{"id" => UUIDv7.generate(), "list_id" => c.list.id, "title" => long}, c.ann)
    assert {:ok, _} = Router.call("POST", "tasks", %{"id" => UUIDv7.generate(), "list_id" => c.list.id, "title" => String.slice(long, 0, 255)}, c.ann)

    # A title that's already long (from before the limit) isn't checked unless it changes.
    Wx.Repo.update_all(Ecto.Query.where(Wx.Task, id: ^c.task.id), set: [title: long])
    assert {:ok, _} = Router.call("PUT", "tasks/#{c.task.id}", %{"revision" => reload(c.task).revision, "completed" => true}, c.ann)
    assert Wx.Task.fit_title(long) |> String.length() == 255
  end

  test "a note edit bumps the list chain, not the to-do", c do
    note = note!(c.ann, c.task)
    rows = [note, c.task, c.list, membership!(c.ann, c.list), membership!(c.bob, c.list), c.ann, c.bob, root!(c.ann), root!(c.bob)]
    watched = Enum.map(rows, &reload/1)
    [note, _task | expected_rest] = watched

    assert_bumped(watched, [note | expected_rest], fn ->
      {:ok, _} = ListItems.update(c.ann, :note, note.id, %{"revision" => note.revision, "body" => Base.encode64("edited"), "plain_text" => "edited"})
    end)
  end

  test "notes round-trip their Automerge bytes and projections over the API", c do
    bytes = <<0, 1, 2, 255>>
    params = %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "body" => Base.encode64(bytes), "plain_text" => "x",
               "checklist" => [%{"text" => "a", "checked" => true}], "checklist_total" => 1, "checklist_done" => 1}

    {:ok, %{object: object}} = Router.call("POST", "/notes", params, c.ann)
    assert Base.decode64!(object.body) == bytes
    assert object.checklist_done == 1
    assert {:ok, %{revisions: [%{id: id}]}} = Router.call("GET", "/notes/revisions", %{"list_id" => c.list.id}, c.bob)
    assert id == object.id
  end

  test "commenters can comment but not write notes; only authors edit comments", c do
    assert {:error, :forbidden} =
             ListItems.create(c.bob, :note, %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "body" => Base.encode64("x")})

    {:ok, %{value: comment}} = ListItems.create(c.bob, :comment, %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "text" => "Got it"})
    assert {:error, :forbidden} = ListItems.update(c.ann, :comment, comment.id, %{"revision" => comment.revision, "text" => "x"})
    {:ok, %{value: edited}} = ListItems.update(c.bob, :comment, comment.id, %{"revision" => comment.revision, "text" => "Got it!"})
    assert edited.edited_at

    # The owner can remove someone's comment.
    assert {:ok, _} = ListItems.delete(c.ann, :comment, comment.id, %{"revision" => edited.revision})
  end

  test "moving a to-do moves its children and bumps them", c do
    note = note!(c.ann, c.task)
    other = list!(c.ann, "Other")
    task = reload(c.task)
    {:ok, %{changes: changes}} = Tasks.update(c.ann, task.id, %{"revision" => task.revision, "list_id" => other.id})

    moved = reload(note)
    assert moved.list_id == other.id
    assert moved.revision == note.revision + 1
    assert Enum.any?(changes, &match?(%Wx.Note{}, &1))
    assert ListItems.revisions(c.bob, :note, c.list.id) == []
  end

  test "files: create gives an upload URL, ready needs the bytes", c do
    {:ok, result, %{upload_url: url}} =
      Files.create(c.ann, %{"task_id" => c.task.id, "name" => "receipt.jpg", "content_type" => "image/jpeg", "byte_size" => 3})

    file = result.value
    assert url =~ "memory://upload/files/"
    assert {:error, {:invalid, _}} = Files.update(c.ann, file.id, %{"revision" => file.revision, "state" => "ready"})
    assert {:error, 409, _} = Files.download(c.ann, file.id)

    Wx.Storage.Memory.put(file.storage_key, "abc")
    {:ok, %{value: ready}} = Files.update(c.ann, file.id, %{"revision" => file.revision, "state" => "ready"})
    assert ready.state == "ready"
    assert {:ok, %{url: "memory://download/" <> _}} = Files.download(c.bob, file.id)
  end

  test "retrying a create after losing access gets nothing back", c do
    cat = user!("cat")
    share!(c.ann, c.list, cat)
    task_id = UUIDv7.generate()
    {:ok, _} = Router.call("POST", "tasks", %{"id" => task_id, "list_id" => c.list.id, "title" => "Cat's"}, cat)
    {:ok, file_result, %{upload_url: _}} = Files.create(cat, %{"task_id" => task_id, "name" => "a.txt", "content_type" => "text/plain", "byte_size" => 1})

    m = Wx.Repo.get_by!(Wx.ListMembership, list_id: c.list.id, user_id: cat.id)
    {:ok, _} = Wx.Memberships.delete(c.ann, m.id, %{"revision" => m.revision})

    assert {:error, 404, _} = Router.call("POST", "tasks", %{"id" => task_id, "list_id" => c.list.id, "title" => "Cat's"}, cat)
    assert {:error, :not_found} = Files.create(cat, %{"id" => file_result.value.id, "task_id" => task_id, "name" => "a.txt", "content_type" => "text/plain", "byte_size" => 1})
  end

  test "files: a retried create of an uploaded file gets no upload URL", c do
    params = %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "name" => "a.txt", "content_type" => "text/plain", "byte_size" => 3}
    {:ok, result, %{upload_url: _}} = Files.create(c.ann, params)
    Wx.Storage.Memory.put(result.value.storage_key, "abc")
    {:ok, _} = Files.update(c.ann, result.value.id, %{"revision" => result.value.revision, "state" => "ready"})

    assert {:ok, _, extra} = Files.create(c.ann, params)
    refute Map.has_key?(extra, :upload_url)
  end
end
