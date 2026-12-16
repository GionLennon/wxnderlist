defmodule Wx.MixedListsTest do
  @moduledoc "Mixed lists: a list setting; items with a kind (to-do, page, link, file); links between items."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.UUIDv7
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Kitchen")
    share!(ann, list, bob, "viewer")
    {:ok, ann: ann, bob: bob, list: reload(list)}
  end

  defp item!(user, list, title, kind, extra \\ %{}) do
    {:ok, %{object: o}} =
      Router.call("POST", "tasks", Map.merge(%{"id" => UUIDv7.generate(), "list_id" => list.id, "title" => title, "position" => "a#{rem(System.unique_integer([:positive]), 9) + 1}", "kind" => kind}, extra), user)

    o
  end

  test "every list is mixed, and syncs as mixed for older apps; asking for to-dos only changes nothing", c do
    assert reload(c.list).mixed
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => c.list.revision, "mixed" => false, "title" => "Kitchen!"}, c.ann)
    assert {l.title, l.mixed} == {"Kitchen!", true}
    {:ok, %{objects: [seen]}} = Router.call("GET", "lists", %{"ids" => [c.list.id]}, c.bob)
    assert seen.mixed
  end

  test "a null kind or mixed (an old client row) is ignored, not a crash", c do
    todo = item!(c.ann, c.list, "Milk", "todo")
    {:ok, %{object: t}} = Router.call("PUT", "tasks/#{todo.id}", %{"revision" => todo.revision, "starred" => true, "kind" => nil, "due_date" => nil}, c.ann)
    assert {t.kind, t.starred} == {"todo", true}
    {:ok, %{object: t}} = Router.call("PUT", "tasks/#{todo.id}", %{"revision" => t.revision, "completed" => true, "kind" => nil}, c.ann)
    assert t.completed
    list = reload(c.list)
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{list.id}", %{"revision" => list.revision, "title" => "Kitchen!", "mixed" => nil}, c.ann)
    assert {l.title, l.mixed} == {"Kitchen!", list.mixed}
  end

  test "items have kinds; links carry a URL; only to-dos complete", c do
    note = item!(c.ann, c.list, "Measurements", "page")
    link = item!(c.ann, c.list, "Grout colours", "link", %{"url" => "https://example.com/grout"})
    assert {note.kind, link.kind, link.url} == {"page", "link", "https://example.com/grout"}

    assert {:error, _, _} = Router.call("PUT", "tasks/#{note.id}", %{"revision" => note.revision, "completed" => true}, c.ann)
    assert {:error, _, _} = Router.call("POST", "tasks", %{"id" => UUIDv7.generate(), "list_id" => c.list.id, "title" => "x", "position" => "b0", "kind" => "poem"}, c.ann)

    # Turn into a to-do, then it can be ticked.
    {:ok, %{object: todo}} = Router.call("PUT", "tasks/#{note.id}", %{"revision" => note.revision, "kind" => "todo"}, c.ann)
    {:ok, %{object: done}} = Router.call("PUT", "tasks/#{todo.id}", %{"revision" => todo.revision, "completed" => true}, c.ann)
    assert done.completed

    {:ok, entries} = Wx.History.for_task(c.ann, note.id)
    assert Enum.any?(entries, &(&1.text =~ "turned it into a to-do")), inspect(Enum.map(entries, & &1.text))
  end

  test "a page item was called a note: older apps' \"note\" is stored as \"page\"", c do
    old = item!(c.ann, c.list, "Measurements", "note")
    assert old.kind == "page"
    {:ok, %{object: todo}} = Router.call("PUT", "tasks/#{old.id}", %{"revision" => old.revision, "kind" => "todo"}, c.ann)
    {:ok, %{object: back}} = Router.call("PUT", "tasks/#{todo.id}", %{"revision" => todo.revision, "kind" => "note"}, c.ann)
    assert back.kind == "page" and Wx.Repo.get!(Wx.Task, back.id).kind == "page"
    {:ok, entries} = Wx.History.for_task(c.ann, old.id)
    assert Enum.any?(entries, &(&1.text =~ "turned it into a page")), inspect(Enum.map(entries, & &1.text))
  end

  test "items link to items in the same list (or a list you can open); links sync per list and unlink by deleting", c do
    a = item!(c.ann, c.list, "Floor plan", "file")
    b = item!(c.ann, c.list, "Measurements", "page")
    {:ok, %{object: link}} = Router.call("POST", "item_links", %{"id" => UUIDv7.generate(), "task_id" => a.id, "other_task_id" => b.id}, c.ann)
    assert {link.task_id, link.other_task_id, link.list_id} == {a.id, b.id, c.list.id}

    {:ok, %{revisions: [%{id: id}]}} = Router.call("GET", "item_links/revisions", %{"list_id" => c.list.id}, c.bob)
    assert id == link.id

    # In a list ann can't open (cross_list_links_test.exs has the rest).
    elsewhere = item!(c.bob, list!(c.bob, "Other"), "Far away", "todo")
    assert {:error, _, _} = Router.call("POST", "item_links", %{"id" => UUIDv7.generate(), "task_id" => a.id, "other_task_id" => elsewhere.id}, c.ann)
    assert {:error, _, _} = Router.call("POST", "item_links", %{"id" => UUIDv7.generate(), "task_id" => a.id, "other_task_id" => a.id}, c.ann)
    assert {:error, _, _} = Router.call("POST", "item_links", %{"id" => UUIDv7.generate(), "task_id" => a.id, "other_task_id" => b.id}, c.bob)

    {:ok, _} = Router.call("DELETE", "item_links/#{link.id}", %{"revision" => link.revision}, c.ann)
    {:ok, %{revisions: []}} = Router.call("GET", "item_links/revisions", %{"list_id" => c.list.id}, c.bob)
  end
end
