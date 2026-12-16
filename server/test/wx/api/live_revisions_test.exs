defmodule Wx.Api.LiveRevisionsTest do
  @moduledoc """
  Live updates carry the new revision of every row the write bumped in the
  receiver's tree, so an app holding each of them one behind can apply the
  change and skip the walk (docs/architecture.md, "Live updates"). These
  check the revisions are exactly the committed ones, one ahead of before,
  and only the receiver's own.
  """
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Api.{Broadcast, Router}
  alias Wx.{Repo, UUIDv7}

  setup do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Groceries")
    share!(ann, list, bob)
    {:ok, ann: ann, bob: bob, list: reload(list)}
  end

  defp listen(users), do: for(u <- users, do: Phoenix.PubSub.subscribe(Wx.PubSub, Broadcast.topic(u.id)))

  defp schema("root"), do: Wx.Root
  defp schema("user"), do: Wx.User
  defp schema("list"), do: Wx.List
  defp schema("list_membership"), do: Wx.ListMembership
  defp schema("folder_membership"), do: Wx.FolderMembership
  defp schema("shared_folder"), do: Wx.SharedFolder
  defp schema("task"), do: Wx.Task
  defp schema("comment"), do: Wx.Comment

  defp db_revision(%{type: type, id: id}), do: Repo.get!(schema(type), id).revision

  defp keys(revisions), do: revisions |> Enum.map(&{&1.type, &1.id}) |> MapSet.new()

  # Every message for one write; the payloads in arrival order.
  defp messages(n) do
    for _ <- 1..n do
      assert_receive {:wx_change, payload}, 500
      payload
    end
  end

  test "changing a to-do: each person gets their own path, at exactly the committed revisions", %{ann: ann, bob: bob, list: list} do
    task = task!(ann, list, "Oat milk")
    ann_m = membership!(ann, list)
    bob_m = membership!(bob, list)
    before = %{
      {"root", ann.root_id} => root!(ann).revision,
      {"root", bob.root_id} => root!(bob).revision,
      {"list", list.id} => reload(list).revision,
      {"task", task.id} => reload(task).revision,
      {"list_membership", ann_m.id} => reload(ann_m).revision,
      {"list_membership", bob_m.id} => reload(bob_m).revision,
      {"user", ann.id} => reload(ann).revision,
      {"user", bob.id} => reload(bob).revision
    }

    listen([ann, bob])
    {:ok, _} = Router.call("PUT", "/tasks/#{task.id}", %{"revision" => task.revision, "title" => "Rye"}, bob)
    [one, two] = messages(2)

    for {me, other, mine, theirs} <- [{ann, bob, ann_m, bob_m}, {bob, ann, bob_m, ann_m}] do
      payload = Enum.find([one, two], fn p -> Enum.any?(p.revisions, &(&1.type == "root" and &1.id == me.root_id)) end)
      assert payload, "#{me.name} got no message with their root"

      assert keys(payload.revisions) ==
               MapSet.new([
                 {"root", me.root_id},
                 {"user", me.id},
                 {"list_membership", mine.id},
                 {"list", list.id},
                 {"task", task.id}
               ])

      refute {"root", other.root_id} in keys(payload.revisions)
      refute {"list_membership", theirs.id} in keys(payload.revisions)

      for r <- payload.revisions do
        assert r.revision == db_revision(r), "#{r.type} #{r.id}: sent #{r.revision}, committed #{db_revision(r)}"
        assert r.revision == before[{r.type, r.id}] + 1, "#{r.type} moved by #{r.revision - before[{r.type, r.id}]}"
      end

      # The object itself carries the committed revision too.
      assert [%{type: "task", title: "Rye", revision: rev}] = payload.objects
      assert rev == reload(task).revision
    end
  end

  test "completing a repeating to-do: each person gets their own carried reminder live, nobody else's", %{ann: ann, bob: bob, list: list} do
    task = task!(ann, list, "Standup", %{"due_date" => "2027-12-13", "recurrence_type" => "week", "recurrence_interval" => 1})
    rule = %{"mode" => "relative", "day_offset" => -1, "local_time" => "18:00", "time_zone" => "Europe/Berlin"}
    {:ok, _} = Router.call("POST", "/reminders", Map.merge(rule, %{"id" => UUIDv7.generate(), "task_id" => task.id}), ann)
    {:ok, _} = Router.call("POST", "/reminders", Map.merge(rule, %{"id" => UUIDv7.generate(), "task_id" => task.id}), bob)
    listen([ann, bob])
    {:ok, reply} = Router.call("PUT", "/tasks/#{task.id}", %{"revision" => reload(task).revision, "completed" => true}, bob)
    payloads = messages(2)
    # Never in the reply (it goes to whoever wrote, and the reminders are each person's own).
    refute Enum.any?(reply.changes, &(&1.type == "reminder"))

    for me <- [ann, bob] do
      payload = Enum.find(payloads, fn p -> Enum.any?(p.revisions, &(&1.type == "root" and &1.id == me.root_id)) end)
      next = Enum.find(payload.objects, &(&1.type == "task" and &1.completed == false))
      assert [%{user_id: owner, task_id: on, mode: "relative", day_offset: -1, local_time: "18:00"}] = Enum.filter(payload.objects, &(&1.type == "reminder"))
      assert {owner, on} == {me.id, next.id}
    end
  end

  test "a new to-do: the path is bumped, the to-do starts at 1", %{ann: ann, bob: bob, list: list} do
    listen([bob])
    id = UUIDv7.generate()
    {:ok, _} = Router.call("POST", "/tasks", %{"id" => id, "list_id" => list.id, "title" => "Bread"}, ann)
    [payload] = messages(1) |> Enum.filter(fn p -> Enum.any?(p.revisions, &(&1.id == bob.root_id)) end)

    assert [%{type: "task", id: ^id, revision: 1}] = payload.objects
    refute {"task", id} in keys(payload.revisions)
    assert {"list", list.id} in keys(payload.revisions)
    for r <- payload.revisions, do: assert(r.revision == db_revision(r))
  end

  test "a comment: a new child of the list, which is bumped (its to-do isn't)", %{ann: ann, bob: bob, list: list} do
    task = task!(ann, list, "Oat milk")
    listen([bob])
    {:ok, _} = Router.call("POST", "/comments", %{"id" => UUIDv7.generate(), "task_id" => task.id, "text" => "which brand?"}, ann)
    [payload] = messages(1) |> Enum.filter(fn p -> Enum.any?(p.revisions, &(&1.id == bob.root_id)) end)

    refute {"task", task.id} in keys(payload.revisions)
    assert {"list", list.id} in keys(payload.revisions)
    assert [%{type: "comment", revision: 1}] = payload.objects
    for r <- payload.revisions, do: assert(r.revision == db_revision(r))
  end

  test "moving a to-do to a list bob can't read: none of that list's revisions reach bob", %{ann: ann, bob: bob, list: list} do
    private = list!(ann, "Private")
    task = task!(ann, list, "Oat milk")
    listen([bob])
    {:ok, _} = Router.call("PUT", "/tasks/#{task.id}", %{"revision" => task.revision, "list_id" => private.id}, ann)
    [payload] = messages(1) |> Enum.filter(fn p -> Enum.any?(p.revisions, &(&1.id == bob.root_id)) end)

    refute {"list", private.id} in keys(payload.revisions)
    refute {"list_membership", membership!(ann, private).id} in keys(payload.revisions)
    assert [%{gone: true}] = payload.objects
  end

  test "a shared folder: members get the folder and their own folder membership", %{ann: ann, bob: bob} do
    cat = user!("cat")
    {:ok, %{value: folder}} = Wx.Folders.create_shared(ann, %{"id" => UUIDv7.generate(), "title" => "Home"})
    {:ok, %{value: inv}} = Wx.Folders.invite(ann, %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => cat.email})
    {:ok, %{value: fm}} = Wx.Folders.update_membership(cat, inv.id, %{"revision" => inv.revision, "status" => "accepted"})
    {:ok, %{value: list}} = Wx.Lists.create(ann, %{"id" => UUIDv7.generate(), "title" => "Chores", "shared_folder_id" => folder.id})
    _ = bob

    task = task!(ann, list, "Dishes")
    listen([cat])
    {:ok, _} = Router.call("PUT", "/tasks/#{task.id}", %{"revision" => task.revision, "title" => "Laundry"}, ann)
    [payload] = messages(1) |> Enum.filter(fn p -> Enum.any?(p.revisions, &(&1.id == cat.root_id)) end)

    assert {"shared_folder", folder.id} in keys(payload.revisions)
    assert {"folder_membership", fm.id} in keys(payload.revisions)
    assert {"list", list.id} in keys(payload.revisions)
    assert {"task", task.id} in keys(payload.revisions)
    for r <- payload.revisions, do: assert(r.revision == db_revision(r))
    refute Enum.any?(payload.revisions, &(&1.type == "folder_membership" and &1.id != fm.id))
  end

  test "the write's reply and its broadcast agree with the database", %{ann: ann, list: list} do
    task = task!(ann, list, "Oat milk")
    {:ok, %{revisions: bumped}} =
      Wx.Sync.Result.transact(fn ->
        Wx.Sync.Tree.bump(%{tasks: [task.id], users: [ann.id]})
        %Wx.Sync.Result{value: nil}
      end)

    assert %{revision: r} = bumped[{Wx.Task, task.id}]
    assert r == reload(task).revision
    assert bumped[{Wx.Root, ann.root_id}].owners == [ann.id]
  end

  test "outside a write nothing is collected", %{ann: ann} do
    Wx.Sync.Tree.bump(%{users: [ann.id]})
    assert Wx.Sync.Tree.bumped() == %{}
  end
end
