defmodule Wx.DuplicateTest do
  use Wx.DataCase, async: true

  import Ecto.Query
  import Wx.SyncHelpers
  alias Wx.Api.Router

  test "copies open to-dos in order with stars, dates, repeats, subtasks and pages; not notes, members or completed" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Packing")
    share!(ann, list, bob)
    a = task!(ann, list, "passport", %{"starred" => true, "due_date" => "2026-12-01"})
    _b = task!(ann, list, "water plants", %{"recurrence_type" => "week", "recurrence_interval" => 2})
    done = task!(ann, list, "old thing")
    {:ok, _} = Router.call("PUT", "tasks/#{done.id}", %{"revision" => reload(done).revision, "completed" => true}, ann)
    {:ok, %{object: sub}} = Router.call("POST", "subtasks", %{"id" => Wx.UUIDv7.generate(), "task_id" => a.id, "title" => "check expiry", "position" => "a0"}, ann)
    # An old note row, placed on the page by a note block: neither is copied.
    {:ok, note} = Wx.Notes.add(ann, a.id, "an old note")
    old_note_block = %{"id" => Wx.UUIDv7.generate(), "kind" => "note", "ref" => note.id}
    {:ok, _} = Wx.Pages.create(ann, a.id, [Wx.PageBlocks.text_block("Take both"), Wx.PageBlocks.block("subtask", sub.id), old_note_block])

    new_id = Wx.UUIDv7.generate()
    {:ok, %{object: copy, tasks: 2}} = Router.call("POST", "lists/#{list.id}/duplicate", %{"id" => new_id}, bob)
    assert copy.id == new_id and copy.title == "Packing (copy)"

    tasks = Wx.Web.tasks(bob, {:list, new_id})
    assert Enum.map(tasks, & &1.title) == ["passport", "water plants"]
    [p, w] = tasks
    assert p.starred and p.due_date == ~D[2026-12-01]
    assert w.recurrence_type == "week" and w.recurrence_interval == 2
    assert [] = Wx.Repo.all(from n in Wx.Note, where: n.task_id == ^p.id)
    assert [%{id: copied_sub, title: "check expiry"}] = Wx.Repo.all(from s in Wx.Subtask, where: s.task_id == ^p.id)
    assert [%{"kind" => "text", "text" => "Take both"}, %{"kind" => "subtask", "ref" => ^copied_sub}] = Wx.Pages.blocks(Wx.Pages.for_task(bob, p.id))
    # Bob owns the copy alone.
    assert [%{user_id: uid, role: "owner"}] = Wx.Sync.Reads.memberships_for_list(bob, new_id)
    assert uid == bob.id
  end

  test "you can only duplicate lists you can see" do
    ann = user!("ann")
    eve = user!("eve")
    list = list!(ann, "Secret")
    assert {:error, 404, _} = Router.call("POST", "lists/#{list.id}/duplicate", %{"id" => Wx.UUIDv7.generate(), "title" => "Mine now"}, eve)
  end
end
