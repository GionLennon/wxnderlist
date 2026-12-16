defmodule Wx.PagesTest do
  @moduledoc "A to-do's page: one Automerge document per to-do, synced per list like notes."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Automerge, Pages, Repo, UUIDv7}
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob, "commenter")
    task = task!(ann, list, "Lisbon")
    {:ok, ann: ann, bob: bob, list: reload(list), task: task}
  end

  defp post_page(user, task, text, id \\ UUIDv7.generate(), blocks \\ nil) do
    body = Automerge.page_new(blocks || [%{"id" => "t", "kind" => "text", "text" => text}])
    Router.call("POST", "pages", %{"id" => id, "task_id" => task.id, "body" => Base.encode64(body), "plain_text" => text}, user)
  end

  defp subtask!(user, task, title, position \\ "a0") do
    {:ok, %{object: s}} = Router.call("POST", "subtasks", %{"id" => UUIDv7.generate(), "task_id" => task.id, "title" => title, "position" => position}, user)
    s
  end

  test "create, edit and read over the API; the list's revisions list it", c do
    {:ok, %{object: page}} = post_page(c.ann, c.task, "Pack light")
    assert page.task_id == c.task.id and page.list_id == c.list.id and page.created_by_id == c.ann.id
    assert page.type == "page" and page.plain_text == "Pack light"

    body = Automerge.page_apply(Base.decode64!(page.body), [set("t", "Pack light\nBring a book")])
    {:ok, %{object: edited}} = Router.call("PUT", "pages/#{page.id}", %{"revision" => page.revision, "body" => Base.encode64(body), "plain_text" => "Pack light\nBring a book"}, c.ann)
    assert edited.revision > page.revision and Automerge.page_blocks(Base.decode64!(edited.body)) == [text("t", "Pack light\nBring a book")]

    {:ok, %{revisions: [%{id: id}]}} = Router.call("GET", "pages/revisions", %{"list_id" => c.list.id}, c.bob)
    assert id == page.id
    {:ok, %{objects: [read]}} = Router.call("GET", "pages", %{"ids" => [page.id]}, c.bob)
    assert read.plain_text == "Pack light\nBring a book"
    {:ok, %{objects: [_]}} = Router.call("GET", "pages", %{"task_id" => c.task.id}, c.bob)
  end

  test "one page per to-do: a second create gets a 409 with the page that's there; retrying your own create is fine", c do
    id = UUIDv7.generate()
    {:ok, %{object: first}} = post_page(c.ann, c.task, "From the phone", id)
    assert {:ok, %{object: %{id: ^id}}} = post_page(c.ann, c.task, "From the phone", id)
    assert {:error, 409, %{current: current}} = post_page(c.ann, c.task, "From the laptop")
    assert current.id == first.id and current.revision == first.revision

    # After it's deleted, the to-do can have a new one.
    {:ok, _} = Router.call("DELETE", "pages/#{first.id}", %{"revision" => first.revision}, c.ann)
    assert {:ok, %{object: second}} = post_page(c.ann, c.task, "Again")
    assert second.id != first.id
  end

  defp text(id, text), do: %{"id" => id, "kind" => "text", "text" => text}
  defp set(id, text), do: %{"op" => "set_text", "block" => id, "text" => text}
  defp append(blocks), do: %{"op" => "append", "blocks" => blocks}
  defp blocks(c), do: Pages.blocks(Pages.for_task(c.ann, c.task.id))

  test "the server's own create puts its blocks after a page someone made first (without the rows it already places)", c do
    s = subtask!(c.ann, c.task, "Book flights")
    {:ok, _} = post_page(c.ann, c.task, "From the phone", UUIDv7.generate(), [text("b1", "From the phone"), %{"id" => "b2", "kind" => "subtask", "ref" => s.id}])
    {:ok, page} = Pages.create(c.ann, c.task.id, [%{"id" => "b3", "kind" => "subtask", "ref" => s.id}, text("b4", "From the server")])
    assert page.plain_text == "From the phone\n[ ] Book flights\nFrom the server"
  end

  test "permissions are the notes' ones: a commenter can read but not write", c do
    assert {:error, 403, _} = post_page(c.bob, c.task, "Mine")
    {:ok, %{object: page}} = post_page(c.ann, c.task, "Ann's")
    assert {:error, 403, _} = Router.call("PUT", "pages/#{page.id}", %{"revision" => page.revision, "body" => page.body}, c.bob)
    assert {:error, 403, _} = Router.call("DELETE", "pages/#{page.id}", %{"revision" => page.revision}, c.bob)

    eve = user!("eve")
    assert {:error, 404, _} = post_page(eve, c.task, "Eve's")
    assert {:ok, %{objects: []}} = Router.call("GET", "pages", %{"ids" => [page.id]}, eve)
  end

  test "a stale write gets a conflict with the current page, and merging keeps both edits", c do
    {:ok, %{object: page}} = post_page(c.ann, c.task, "one\ntwo")
    base = Base.decode64!(page.body)
    put = fn body, rev -> Router.call("PUT", "pages/#{page.id}", %{"revision" => rev, "body" => Base.encode64(body), "plain_text" => Wx.PageBlocks.plain_text(Automerge.page_blocks(body), %{})}, c.ann) end

    {:ok, _} = put.(Automerge.page_apply(base, [set("t", "zero\none\ntwo")]), page.revision)
    mine = Automerge.page_apply(base, [set("t", "one\ntwo\nthree")])
    assert {:error, 409, %{current: current}} = put.(mine, page.revision)
    merged = Automerge.merge(Base.decode64!(current.body), mine)
    {:ok, %{object: saved}} = put.(merged, current.revision)
    assert saved.plain_text == "zero\none\ntwo\nthree"
  end

  test "an edit bumps the list chain (not the to-do)", c do
    {:ok, %{object: p}} = post_page(c.ann, c.task, "x")
    page = Repo.get!(Wx.Page, p.id)
    watched = Enum.map([page, c.task, c.list, membership!(c.ann, c.list), membership!(c.bob, c.list), c.ann, c.bob, root!(c.ann), root!(c.bob)], &reload/1)
    [row, _task | rest] = watched

    assert_bumped(watched, [row | rest], fn ->
      {:ok, _} = Router.call("PUT", "pages/#{p.id}", %{"revision" => p.revision, "body" => Base.encode64(Automerge.page_apply(page.body, [set("t", "y")])), "plain_text" => "y"}, c.ann)
    end)
  end

  test "the page goes with its to-do: hidden when it's deleted, moved with it, back on undo", c do
    {:ok, %{object: page}} = post_page(c.ann, c.task, "x")
    other = list!(c.ann, "Elsewhere")
    task = reload(c.task)
    {:ok, _} = Router.call("PUT", "tasks/#{task.id}", %{"revision" => task.revision, "list_id" => other.id}, c.ann)
    assert Repo.get!(Wx.Page, page.id).list_id == other.id

    task = reload(c.task)
    {:ok, _} = Router.call("DELETE", "tasks/#{task.id}", %{"revision" => task.revision}, c.ann)
    assert {:ok, %{revisions: []}} = Router.call("GET", "pages/revisions", %{"list_id" => other.id}, c.ann)
  end

  test "history records page edits", c do
    {:ok, page} = Pages.create(c.ann, c.task.id, [text("b1", "First")])
    {:ok, _} = Pages.edit(c.ann, page.id, [%{"op" => "set_text", "block" => "b1", "text" => "First\nSecond"}])
    {:ok, entries} = Wx.History.for_task(c.ann, c.task.id)
    texts = Enum.map(entries, & &1.text)
    assert Enum.any?(texts, &String.contains?(&1, "created the page"))
    assert Enum.any?(texts, &String.contains?(&1, "edited the page"))
  end

  test "drawing on the server: blocks in place, the rest after, plain text from the rows", c do
    s1 = subtask!(c.ann, c.task, "Book flights", "a1")
    s2 = subtask!(c.ann, c.task, "Pack", "a0")
    {:ok, page} = Pages.create(c.ann, c.task.id, [text("b1", "Plan"), %{"id" => "b2", "kind" => "subtask", "ref" => s1.id}])
    assert page.plain_text == "Plan\n[ ] Book flights"

    assert Pages.draw(c.ann, c.task.id) == [
             %{"kind" => "text", "block" => "b1", "text" => "Plan"},
             %{"kind" => "subtask", "id" => s1.id, "block" => "b2", "placed" => true},
             %{"kind" => "subtask", "id" => s2.id, "placed" => false},
             %{"kind" => "end"}
           ]
  end

  test "export leaves out the document; a backup restores the page with its blocks pointing at the restored rows", c do
    s = subtask!(c.ann, c.task, "Book flights")
    {:ok, _} = Pages.create(c.ann, c.task.id, [text("b1", "Plan"), %{"id" => "b2", "kind" => "subtask", "ref" => s.id}, %{"id" => "b3", "kind" => "note", "ref" => UUIDv7.generate()}, text("b4", "End")])

    [exported] = Wx.Export.for_user(c.ann).pages
    refute Map.has_key?(exported, :body)

    carol = user!("carol")
    {:ok, counts} = Wx.Backup.restore(carol, elem(Wx.Backup.export(c.ann), 1))
    assert counts.pages == 1

    restored = Repo.one!(from p in Wx.Page, where: p.created_by_id == ^carol.id)
    [new_subtask] = Repo.all(from s in Wx.Subtask, where: s.task_id == ^restored.task_id)
    # The note's block went (its row didn't come along), so the text around it joined.
    assert Automerge.page_blocks(restored.body) == [text("b1", "Plan"), %{"id" => "b2", "kind" => "subtask", "ref" => new_subtask.id}, text("b4", "End")]
  end

  describe "write_from (the web's detail page)" do
    test "no page: blank text writes nothing; text makes the page", c do
      assert {:ok, nil} = Pages.write_from(c.ann, c.task.id, nil, [append([text("b1", "  ")])])
      assert Pages.for_task(c.ann, c.task.id) == nil
      assert {:ok, %{page_id: id, body: body}} = Pages.write_from(c.ann, c.task.id, nil, [append([text("b1", "Pack light")])])
      assert Pages.for_task(c.ann, c.task.id).id == id and Automerge.page_blocks(body) == [text("b1", "Pack light")]
    end

    test "only what changed since editing began is written: an edit made meanwhile stays", c do
      {:ok, page} = Pages.create(c.ann, c.task.id, [text("b1", "Pack light\nBring a book")])
      base = Pages.base(c.ann, c.task.id)
      # Ann adds a line and a block on another device while she types here.
      {:ok, _} = Pages.edit(c.ann, page.id, [set("b1", "Pack light\nBring a book\nPassport!"), append([%{"id" => "b2", "kind" => "divider"}])])
      {:ok, next} = Pages.write_from(c.ann, c.task.id, base, [set("b1", "Pack very light\nBring a book")])
      assert blocks(c) == [text("b1", "Pack very light\nBring a book\nPassport!"), %{"id" => "b2", "kind" => "divider"}]

      # The next save of the same editing adds only what's new (nothing twice).
      {:ok, _} = Pages.write_from(c.ann, c.task.id, next, [set("b1", "Pack very light\nBring two books")])
      assert blocks(c) == [text("b1", "Pack very light\nBring two books\nPassport!"), %{"id" => "b2", "kind" => "divider"}]
    end

    test "unchanged text writes nothing", c do
      {:ok, page} = Pages.create(c.ann, c.task.id, [text("b1", "Same")])
      {:ok, _} = Pages.write_from(c.ann, c.task.id, Pages.base(c.ann, c.task.id), [set("b1", "Same")])
      assert Pages.for_task(c.ann, c.task.id).revision == page.revision
    end

    test "a page made elsewhere while this one was being written: my ops go on it", c do
      {:ok, _} = Pages.create(c.ann, c.task.id, [text("b1", "From the phone")])
      {:ok, next} = Pages.write_from(c.ann, c.task.id, nil, [append([text("b2", "From the laptop")])])
      assert Automerge.page_blocks(next.body) == [text("b1", "From the phone"), text("b2", "From the laptop")]
    end
  end

  test "remove_row takes a deleted row's blocks off the page", c do
    s = subtask!(c.ann, c.task, "Book flights")
    {:ok, _} = Pages.create(c.ann, c.task.id, [text("b1", "Top"), %{"id" => "b2", "kind" => "subtask", "ref" => String.upcase(s.id)}, text("b3", "Bottom")])
    {:ok, _} = Pages.remove_row(c.ann, c.task.id, s.id)
    assert blocks(c) == [text("b1", "Top\nBottom")]
  end

  test "duplicating a list copies the page, its blocks pointing at the copies", c do
    s = subtask!(c.ann, c.task, "Book flights")
    {:ok, _} = Pages.create(c.ann, c.task.id, [text("b1", "Plan"), %{"id" => "b2", "kind" => "subtask", "ref" => s.id}])
    {:ok, %{object: copy}} = Router.call("POST", "lists/#{c.list.id}/duplicate", %{"id" => UUIDv7.generate()}, c.ann)

    [page] = Repo.all(from p in Wx.Page, where: p.list_id == ^copy.id)
    [sub] = Repo.all(from s in Wx.Subtask, where: s.list_id == ^copy.id)
    assert Automerge.page_blocks(page.body) == [text("b1", "Plan"), %{"id" => "b2", "kind" => "subtask", "ref" => sub.id}]
    assert page.plain_text == "Plan\n[ ] Book flights"
  end
end
