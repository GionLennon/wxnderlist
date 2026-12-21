defmodule Wx.HistoryTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{History, Repo}
  alias Wx.Api.Router

  defp put(user, task, changes), do: {:ok, _} = Router.call("PUT", "tasks/#{task.id}", Map.put(changes, "revision", reload(task).revision), user)

  test "a to-do's history: who did what, newest first, with field changes; restoring a version" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(ann, list, "pack")
    put(ann, task, %{"title" => "pack bags"})
    put(bob, task, %{"completed" => true, "starred" => true})

    {:ok, [latest, renamed, created]} = History.for_task(ann, task.id)
    assert latest.actor == "bob" and latest.text == "completed “pack bags”, starred “pack bags”"
    assert renamed.actor == "ann" and renamed.text == "renamed the to-do from “pack” to “pack bags”"
    assert created.action == "created" and created.text == "created the to-do “pack”"

    # Back to how it was created.
    assert :ok = History.restore(ann, created.id)
    t = Repo.get!(Wx.Task, task.id)
    assert t.title == "pack" and not t.completed and not t.starred
    {:ok, [restored | rest]} = History.for_task(ann, task.id)
    assert restored.actor == "ann" and restored.text =~ "renamed the to-do from “pack bags” to “pack”"
    # The restore is its own entry; nothing earlier was swallowed.
    assert length(rest) == 3
  end

  test "each thing keeps its newest entries, the oldest going first" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(ann, list, "v0")
    # Two people taking turns, so no two edits fold into one entry.
    for {who, n} <- Enum.zip(Stream.cycle([bob, ann]), 1..5), do: put(who, task, %{"title" => "v#{n}"})
    assert History.trim(3, only: [task.id]) == 3
    Process.put(:wx_history_max_entries, 3)

    {:ok, entries} = History.for_task(ann, task.id)
    # The oldest kept (v3) is what v4 is compared with: older ones are gone, so it isn't "created".
    assert Enum.map(entries, & &1.text) == ["renamed the to-do from “v4” to “v5”", "renamed the to-do from “v3” to “v4”"]
    assert Repo.aggregate(from(e in History.Entry, where: e.entity_id == ^task.id), :count) == 3
  end

  test "rapid edits by one person collapse into one entry; another person's edit doesn't" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(ann, list, "a")
    put(ann, task, %{"title" => "ab"})
    put(ann, task, %{"title" => "abc"})
    put(ann, task, %{"title" => "abcd"})
    {:ok, entries} = History.for_task(ann, task.id)
    assert Enum.map(entries, & &1.text) == ["renamed the to-do from “a” to “abcd”", "created the to-do “a”"]
    put(bob, task, %{"title" => "abcde"})
    assert length(elem(History.for_task(ann, task.id), 1)) == 3
  end

  test "restoring right after your own edits is its own entry (not collapsed into them)" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    task = task!(ann, list, "stamps")
    put(ann, task, %{"title" => "forever stamps", "starred" => true})
    put(ann, task, %{"completed" => true})
    {:ok, entries} = History.for_task(ann, task.id)
    assert length(entries) == 3
    :ok = History.restore(ann, List.last(entries).id)
    {:ok, [restored | rest]} = History.for_task(ann, task.id)
    assert length(rest) == 3
    assert restored.text =~ "renamed the to-do from “forever stamps” to “stamps”"
    assert restored.text =~ "reopened"
  end

  test "deleting and bringing back; restoring a version from before the delete" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    task = task!(ann, list, "keep me")
    {:ok, _} = Router.call("DELETE", "tasks/#{task.id}", %{"revision" => reload(task).revision}, ann)
    {:ok, [deleted, created]} = History.for_task(ann, task.id)
    assert deleted.action == "deleted"
    assert :ok = History.restore(ann, created.id)
    assert is_nil(Repo.get!(Wx.Task, task.id).deleted_at)
    {:ok, [back | _]} = History.for_task(ann, task.id)
    assert back.action == "restored"
  end

  test "notes and comments show up in the to-do's history" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    task = task!(ann, list, "pack")
    {:ok, note} = Wx.Notes.add(ann, task.id, "- [ ] socks")
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "don't forget"}, ann)
    {:ok, entries} = History.for_task(ann, task.id)
    assert Enum.map(entries, & &1.text) == ["created a comment", "created a note", "created the to-do “pack”"]

    # Restoring a note version puts the text back (as an ordinary edit).
    {:ok, _} = Wx.Notes.set_text(ann, note.id, "- [x] socks")
    {:ok, entries} = History.for_task(ann, task.id)
    note_created = Enum.find(entries, &(&1.entity == "note" and &1.action == "created"))
    assert :ok = History.restore(ann, note_created.id)
    assert Repo.get!(Wx.Note, note.id).plain_text == "- [ ] socks"
  end

  test "a list goes back to how it was at a moment" do
    ann = user!("ann")
    list = list!(ann, "Groceries")
    milk = task!(ann, list, "milk")
    eggs = task!(ann, list, "eggs")
    moment = DateTime.utc_now()
    Process.sleep(5)
    bread = task!(ann, list, "bread")
    {:ok, _} = Router.call("DELETE", "tasks/#{milk.id}", %{"revision" => reload(milk).revision}, ann)
    put(ann, eggs, %{"title" => "a dozen eggs", "completed" => true})
    {:ok, _} = Router.call("PUT", "lists/#{list.id}", %{"revision" => reload(list).revision, "title" => "Shopping"}, ann)

    {:ok, list_history} = History.for_list(ann, list.id)
    assert hd(list_history).text == "renamed the list from “Groceries” to “Shopping”"

    assert {:ok, %{restored: true}} = Router.call("POST", "lists/#{list.id}/restore", %{"at" => DateTime.to_iso8601(moment)}, ann)
    assert Repo.get!(Wx.List, list.id).title == "Groceries"
    assert is_nil(Repo.get!(Wx.Task, milk.id).deleted_at)
    e = Repo.get!(Wx.Task, eggs.id)
    assert e.title == "eggs" and not e.completed
    assert Repo.get!(Wx.Task, bread.id).deleted_at
  end

  test "only people who can see the list see its history or restore from it" do
    ann = user!("ann")
    eve = user!("eve")
    list = list!(ann, "Secret")
    task = task!(ann, list, "plan")
    assert {:error, 404, _} = Router.call("GET", "history", %{"task_id" => task.id}, eve)
    assert {:error, 404, _} = Router.call("GET", "history", %{"list_id" => list.id}, eve)
    {:ok, [entry]} = History.for_task(ann, task.id)
    assert {:error, 404, _} = Router.call("POST", "history/#{entry.id}/restore", %{}, eve)
    assert {:ok, %{history: [_]}} = Router.call("GET", "history", %{"task_id" => task.id}, ann)
  end

  test "restoring a list to something that isn't a time is refused" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    assert {:error, 422, %{message: message}} = Wx.Api.Router.call("POST", "lists/#{list.id}/restore", %{"at" => "yesterday"}, ann)
    assert message =~ "date and time"
  end
end
