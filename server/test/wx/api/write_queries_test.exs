defmodule Wx.Api.WriteQueriesTest do
  @moduledoc """
  How many queries each kind of write makes, through the API as an app sends it, in a list
  shared by five people (the load test's shape). Fewer queries and round trips per write is how
  writes get faster (docs/load-testing.md): these are ceilings, lowered as writes get cheaper,
  so a count can't creep back up unnoticed.
  """
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Api.Router

  setup do
    [ann | others] = for n <- 1..5, do: user!("p#{n}")
    list = list!(ann, "Shared")
    for o <- others, do: share!(ann, list, o)
    other = list!(ann, "Another")
    for o <- others, do: share!(ann, other, o)
    task = task!(ann, list, "First") |> reload()
    %{ann: ann, bob: hd(others), list: list, other: other, task: task}
  end

  defp count(fun) do
    {reply, n} = count_queries(fun)
    assert {:ok, _} = reply
    n
  end

  @ceilings %{add: 13, change: 11, complete: 11, comment: 21, move: 26}

  test "add a to-do", %{ann: ann, list: list} do
    n = count(fn -> Router.request("POST", "tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => "x"}, ann) end)
    assert n <= @ceilings.add
  end

  test "change a to-do", %{ann: ann, task: task} do
    n = count(fn -> Router.request("PUT", "tasks/#{task.id}", %{"revision" => task.revision, "title" => "y"}, ann) end)
    assert n <= @ceilings.change
  end

  test "complete a to-do", %{ann: ann, task: task} do
    n = count(fn -> Router.request("PUT", "tasks/#{task.id}", %{"revision" => task.revision, "completed" => true}, ann) end)
    assert n <= @ceilings.complete
  end

  test "comment", %{bob: bob, task: task} do
    n = count(fn -> Router.request("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "hi"}, bob) end)
    assert n <= @ceilings.comment
  end

  test "move a to-do to another list", %{ann: ann, task: task, other: other} do
    n = count(fn -> Router.request("PUT", "tasks/#{task.id}", %{"revision" => task.revision, "list_id" => other.id}, ann) end)
    assert n <= @ceilings.move
  end

  describe "in a shared folder (how the load test shares)" do
    setup %{ann: ann} do
      others = for n <- 1..4, do: user!("f#{n}")
      folder_id = Wx.UUIDv7.generate()
      {:ok, _} = Router.call("POST", "shared_folders", %{"id" => folder_id, "title" => "Load", "membership_id" => Wx.UUIDv7.generate()}, ann)
      list_id = Wx.UUIDv7.generate()
      {:ok, _} = Router.call("POST", "lists", %{"id" => list_id, "title" => "In it", "shared_folder_id" => folder_id}, ann)

      for o <- others do
        {:ok, %{object: m}} = Router.call("POST", "folder_memberships", %{"id" => Wx.UUIDv7.generate(), "shared_folder_id" => folder_id, "email" => o.email}, ann)
        {:ok, _} = Router.call("PUT", "folder_memberships/#{m.id}", %{"revision" => m.revision, "status" => "accepted"}, o)
      end

      {:ok, %{object: task}} = Router.call("POST", "tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list_id, "title" => "First"}, ann)
      %{folder_list: list_id, folder_task: task, folk: hd(others)}
    end

    @in_folder %{add: 14, change: 12, comment: 22}

    test "add, change and comment", %{ann: ann, folk: folk, folder_list: list_id, folder_task: task} do
      add = count(fn -> Router.request("POST", "tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list_id, "title" => "x"}, ann) end)
      change = count(fn -> Router.request("PUT", "tasks/#{task.id}", %{"revision" => task.revision, "title" => "y"}, folk) end)
      comment = count(fn -> Router.request("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "hi"}, folk) end)
      assert add <= @in_folder.add
      assert change <= @in_folder.change
      assert comment <= @in_folder.comment
    end
  end
end
