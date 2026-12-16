defmodule Wx.DeletedAtSweeperTest do
  @moduledoc "deleted_at sweeping (Wx.DeletedAtSweeper): what goes, and above all what stays."
  use Wx.DataCase, async: false
  import Wx.SyncHelpers
  alias Wx.{Accounts, Attachment, DeletedAtSweeper, Files, Repo, Task, UUIDv7, User}
  alias Wx.Api.Router

  defp days_ago(n), do: DateTime.add(DateTime.utc_now(), -n * 86_400)
  defp age(%mod{id: id}, days), do: {1, _} = Repo.update_all(where(mod, id: ^id), set: [deleted_at: days_ago(days)])
  defp delete!(path, row, user), do: {:ok, _} = Router.call("DELETE", "#{path}/#{row.id}", %{"revision" => reload(row).revision}, user)
  defp post!(path, params, user), do: elem(Router.call("POST", path, Map.put_new(params, "id", UUIDv7.generate()), user), 1).object
  defp there?(schema, id), do: Repo.get(schema, id) != nil

  # A to-do with one of everything. Returns [{schema, id}] and the file's storage key.
  defp full!(user, list, title \\ "Bike") do
    task = task!(user, list, title)
    add = fn path, params -> post!(path, Map.put(params, "task_id", task.id), user).id end

    {:ok, %{value: file}, _} = Files.create(user, %{"id" => UUIDv7.generate(), "task_id" => task.id, "name" => "a", "content_type" => "text/plain", "byte_size" => 3})
    Wx.Storage.Memory.put(file.storage_key, "abc")
    {:ok, _} = Files.update(user, file.id, %{"revision" => file.revision, "state" => "ready"})
    {:ok, note} = Wx.Notes.add(user, task.id, "secret plan")
    {:ok, page} = Wx.Pages.create(user, task.id, [%{"id" => Wx.UUIDv7.generate(), "kind" => "text", "text" => "the page"}])

    rows = [
      {Task, task.id}, {Wx.Subtask, add.("subtasks", %{"title" => "s", "position" => "a0"})}, {Wx.Comment, add.("comments", %{"text" => "c"})},
      {Wx.Link, add.("links", %{"url" => "https://example.com", "position" => "a0"})}, {Wx.Note, note.id}, {Wx.Page, page.id}, {Attachment, file.id},
      {Wx.Reminder, add.("reminders", %{"remind_at" => DateTime.to_iso8601(DateTime.utc_now())})}
    ]

    {task, rows, file.storage_key}
  end


  setup do
    ann = user!("ann")
    {:ok, ann: ann, list: list!(ann, "Trip")}
  end

  test "a to-do deleted 30 days ago goes, with everything on it; 29 days ago stays and can come back", c do
    {old, old_rows, old_key} = full!(c.ann, c.list)
    {recent, recent_rows, recent_key} = full!(c.ann, c.list)
    {live, live_rows, live_key} = full!(c.ann, c.list)
    post!("item_links", %{"task_id" => live.id, "other_task_id" => old.id}, c.ann)
    for t <- [old, recent], do: delete!("tasks", t, c.ann)
    age(old, 31)
    age(recent, 29)

    assert %{tasks: 1, lists: 0} = DeletedAtSweeper.counts()
    assert %{tasks: 1, lists: 0} = DeletedAtSweeper.run()
    for {schema, id} <- old_rows, do: refute(there?(schema, id), inspect(schema))
    refute Wx.Storage.exists?(old_key)
    assert Repo.all(from h in Wx.History.Entry, where: h.task_id == ^old.id) == []
    for {schema, id} <- recent_rows ++ live_rows, do: assert(there?(schema, id), inspect(schema))
    assert Wx.Storage.exists?(recent_key) and Wx.Storage.exists?(live_key)
    assert {:ok, _} = Router.call("POST", "tasks/#{recent.id}/restore", %{}, c.ann)
    assert DeletedAtSweeper.run() |> Map.values() |> Enum.sum() == 0
  end

  test "counting sweeps nothing, and off means it only counts", c do
    {old, rows, key} = full!(c.ann, c.list)
    delete!("tasks", old, c.ann)
    age(old, 60)
    DeletedAtSweeper.counts()
    refute DeletedAtSweeper.on?()
    :ok = DeletedAtSweeper.perform(%Oban.Job{})
    for {schema, id} <- rows, do: assert(there?(schema, id))
    assert Wx.Storage.exists?(key)
    Application.put_env(:wxnderlist, :sweep_deleted_at, true)
    on_exit(fn -> Application.delete_env(:wxnderlist, :sweep_deleted_at) end)
    :ok = DeletedAtSweeper.perform(%Oban.Job{})
    refute there?(Task, old.id)
  end

  test "a file or note deleted on its own goes; its to-do stays", c do
    {task, rows, key} = full!(c.ann, c.list)
    {Attachment, file_id} = List.keyfind(rows, Attachment, 0)
    {Wx.Note, note_id} = List.keyfind(rows, Wx.Note, 0)
    delete!("files", Repo.get!(Attachment, file_id), c.ann)
    delete!("notes", Repo.get!(Wx.Note, note_id), c.ann)
    for r <- [Repo.get!(Attachment, file_id), Repo.get!(Wx.Note, note_id)], do: age(r, 31)
    assert %{items: 2, tasks: 0} = DeletedAtSweeper.run()
    refute there?(Attachment, file_id) or there?(Wx.Note, note_id) or Wx.Storage.exists?(key)
    refute Repo.exists?(from h in Wx.History.Entry, where: h.entity_id == ^note_id)
    assert there?(Task, task.id) and Repo.exists?(from h in Wx.History.Entry, where: h.task_id == ^task.id)
  end

  test "a deleted list: 30 days, everything in it, even to-dos nobody deleted one by one", c do
    {_, rows, key} = full!(c.ann, c.list)
    other = list!(c.ann, "Other")
    {_, other_rows, _} = full!(c.ann, other)
    delete!("lists", c.list, c.ann)
    age(c.list, 29)
    assert %{lists: 0} = DeletedAtSweeper.run()
    age(c.list, 31)
    assert %{lists: 1} = DeletedAtSweeper.run()
    for {schema, id} <- [{Wx.List, c.list.id} | rows], do: refute(there?(schema, id), inspect(schema))
    refute Wx.Storage.exists?(key)
    refute Repo.exists?(from m in Wx.ListMembership, where: m.list_id == ^c.list.id)
    for {schema, id} <- [{Wx.List, other.id} | other_rows], do: assert(there?(schema, id))
  end

  describe "a deleted account" do
    defp leave!(user, days) do
      :ok = Accounts.delete_account(user)
      age(user, days)
      Repo.update_all(from(l in Wx.List, where: l.created_by_id == ^user.id and not is_nil(l.deleted_at)), set: [deleted_at: days_ago(days)])
    end

    test "what only they had goes after 7 days, not 6", c do
      {_, rows, key} = full!(c.ann, c.list)
      {_, inbox_rows, _} = full!(c.ann, inbox!(c.ann))
      {:ok, _} = Router.call("POST", "settings", %{"id" => UUIDv7.generate(), "key" => "sounds", "value" => "false"}, c.ann)
      {:ok, %{agent: agent}} = Wx.Agents.create(c.ann, nil, "claude")
      leave!(c.ann, 6)
      DeletedAtSweeper.run()
      for {schema, id} <- rows ++ inbox_rows, schema != Wx.Reminder, do: assert(there?(schema, id), inspect(schema))
      leave!(Repo.get!(User, c.ann.id), 8)
      # Their agent went with them (Accounts.delete_account), at the same time.
      age(Repo.get!(User, agent.id), 8)
      DeletedAtSweeper.run()
      for {schema, id} <- [{Wx.List, c.list.id} | rows ++ inbox_rows], do: refute(there?(schema, id), inspect(schema))
      refute Wx.Storage.exists?(key)
      for schema <- [Wx.Setting, Wx.McpUrls.McpUrl, Wx.ApiToken], id <- [c.ann.id, agent.id], do: refute(Repo.exists?(from r in schema, where: r.user_id == ^id), inspect(schema))
      assert %{accounts: 0, lists: 0} = DeletedAtSweeper.counts()
    end

    test "a list handed on stays, with what they wrote and their name", c do
      bob = user!("bob")
      share!(c.ann, c.list, bob)
      {_, rows, key} = full!(c.ann, c.list)
      leave!(c.ann, 60)
      DeletedAtSweeper.run()
      for {schema, id} <- rows, schema != Wx.Reminder, do: assert(there?(schema, id), inspect(schema))
      assert Wx.Storage.exists?(key)
      assert Wx.Sync.Reads.readable_list?(bob, c.list.id)
      assert Repo.get!(User, c.ann.id).name == "ann"
    end

    test "a list someone else was in keeps its 30 days", c do
      bob = user!("bob")
      share!(c.ann, c.list, bob)
      {_, rows, _} = full!(c.ann, c.list)
      delete!("lists", c.list, c.ann)
      leave!(c.ann, 10)
      assert %{lists: n} = DeletedAtSweeper.run()
      # Ann's own Inbox went; the list Bob had been in didn't.
      assert n >= 1
      for {schema, id} <- [{Wx.List, c.list.id} | rows], schema != Wx.Reminder, do: assert(there?(schema, id), inspect(schema))
    end
  end

  test "shared and private folders go once their lists have", c do
    shared = post!("shared_folders", %{"title" => "Home"}, c.ann)
    private = post!("private_folders", %{"title" => "Work"}, c.ann)
    list = post!("lists", %{"title" => "In it", "shared_folder_id" => shared.id}, c.ann)
    delete!("shared_folders", Repo.get!(Wx.SharedFolder, shared.id), c.ann)
    delete!("private_folders", Repo.get!(Wx.PrivateFolder, private.id), c.ann)
    for r <- [Repo.get!(Wx.SharedFolder, shared.id), Repo.get!(Wx.PrivateFolder, private.id), Repo.get!(Wx.List, list.id)], do: age(r, 31)
    assert %{lists: 1, folders: 2} = DeletedAtSweeper.run()
    refute there?(Wx.SharedFolder, shared.id) or there?(Wx.PrivateFolder, private.id) or there?(Wx.List, list.id)
  end

  test "a device that was away can't bring a swept thing back", c do
    {old, rows, _} = full!(c.ann, c.list)
    {Wx.Comment, comment_id} = List.keyfind(rows, Wx.Comment, 0)
    gone = list!(c.ann, "Gone")
    live = task!(c.ann, c.list, "Live")
    delete!("tasks", old, c.ann)
    delete!("lists", gone, c.ann)
    for r <- [old, gone], do: age(r, 31)
    DeletedAtSweeper.run()
    assert {:error, 404, _} = Router.call("POST", "tasks", %{"id" => old.id, "list_id" => c.list.id, "title" => "Bike"}, c.ann)
    assert {:error, 404, _} = Router.call("POST", "lists", %{"id" => gone.id, "title" => "Gone"}, c.ann)
    assert {:error, 404, _} = Router.call("POST", "comments", %{"id" => comment_id, "task_id" => live.id, "text" => "c"}, c.ann)
    # Only the id was kept, and not forever.
    assert Repo.get!(DeletedAtSweeper.Swept, old.id)
    Repo.update_all(DeletedAtSweeper.Swept, set: [swept_at: days_ago(400)])
    DeletedAtSweeper.run()
    refute DeletedAtSweeper.swept?(old.id)
  end

  test "old sign-in codes (which hold an email) go; ones still good stay", _c do
    {:ok, _} = Wx.SignIn.start("old@example.com")
    {:ok, _} = Wx.SignIn.start("new@example.com")
    Repo.update_all(from(r in Wx.SignIn.Request, where: r.email == "old@example.com"), set: [expires_at: days_ago(2)])
    DeletedAtSweeper.run()
    assert Repo.all(from r in Wx.SignIn.Request, select: r.email) == ["new@example.com"]
  end

  test "bytes storage wouldn't delete are tried again until they're gone", c do
    {old, _, key} = full!(c.ann, c.list)
    delete!("tasks", old, c.ann)
    age(old, 31)

    Wx.FailingStorage.with_failing_storage(fn -> assert %{tasks: 1} = DeletedAtSweeper.run() end)
    refute there?(Task, old.id)
    assert Wx.Storage.Memory.get(key) == "abc"
    assert %{count: 1, oldest: %DateTime{}} = Wx.Storage.Deletions.waiting()

    Wx.FailingStorage.with_failing_storage(fn -> assert DeletedAtSweeper.perform(%Oban.Job{}) == :ok end)
    assert Wx.Storage.Memory.get(key) == "abc"

    # Even with sweeping off: the row is gone already.
    assert DeletedAtSweeper.perform(%Oban.Job{}) == :ok
    assert Wx.Storage.Memory.get(key) == nil
    assert %{count: 0} = Wx.Storage.Deletions.waiting()
  end

  test "a deletion that's rolled back keeps the bytes", c do
    {_, _, key} = full!(c.ann, c.list)
    Repo.transaction(fn -> Wx.Storage.Deletions.later([key]) && Repo.rollback(:no) end)
    assert Wx.Storage.Deletions.run() == 0
    assert Wx.Storage.Memory.get(key) == "abc"
  end
end
