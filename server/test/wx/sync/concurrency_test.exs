defmodule Wx.Sync.ConcurrencyTest do
  # Real concurrent transactions, outside the SQL sandbox, to prove the lock
  # order never deadlocks. Runs after the async tests and truncates afterwards.
  use ExUnit.Case, async: false

  import Wx.SyncHelpers
  alias Wx.{Folders, Lists, Memberships, Repo, Tasks, UUIDv7}

  @tables ~w(tasks list_memberships folder_memberships private_folders lists shared_folders api_tokens users roots)

  setup do
    Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)

    on_exit(fn ->
      Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
      Repo.query!("TRUNCATE #{Enum.join(@tables, ", ")} CASCADE")
      Ecto.Adapters.SQL.Sandbox.mode(Repo, :manual)
    end)

    :ok
  end

  @tag timeout: 120_000
  test "many overlapping writes finish without deadlocks or lost bumps" do
    ann = user!("ann")
    bob = user!("bob")
    a = list!(ann, "A")
    b = list!(ann, "B")
    share!(ann, a, bob)
    share!(ann, b, bob)

    # A shared folder both belong to, holding list C. List A moves in and out of it.
    {:ok, %{value: folder}} = Folders.create_shared(ann, %{"id" => UUIDv7.generate(), "title" => "F"})

    {:ok, %{value: invite}} =
      Folders.invite(ann, %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => bob.email})

    {:ok, _} = Folders.update_membership(bob, invite.id, %{"revision" => invite.revision, "status" => "accepted"})
    {:ok, %{value: c}} = Lists.create(ann, %{"id" => UUIDv7.generate(), "title" => "C", "shared_folder_id" => folder.id})

    world = %{ann: ann, users: [ann, bob], lists: [a, b, c], a: a, b: b, folder: folder}
    tasks = for i <- 1..6, do: task!(ann, Enum.random([a, b, c]), "Task #{i}")

    results =
      1..400
      |> Task.async_stream(
        fn i -> with_retries(fn -> random_op(i, world, tasks) end) end,
        max_concurrency: 16,
        timeout: 30_000
      )
      |> Enum.to_list()

    # Refusals are expected (list A left Bob's reach mid-flight, say). Crashes and deadlocks are not.
    failures =
      Enum.reject(results, fn
        {:ok, {:ok, _}} -> true
        {:ok, {:error, reason}} when reason in [:not_found, :forbidden] -> true
        {:ok, {:error, {:invalid, "the list is already there"}}} -> true
        _ -> false
      end)

    assert failures == [], "#{length(failures)} operations failed: #{inspect(Enum.take(failures, 3))}"
    assert root!(ann).revision > 100
    assert root!(bob).revision > 100
  end

  defp random_op(i, world, tasks) do
    user = Enum.random(world.users)

    case rem(i, 7) do
      0 ->
        t = reload(Enum.random(tasks))
        Tasks.update(user, t.id, %{"revision" => t.revision, "title" => "edit #{i}"})

      1 ->
        t = reload(Enum.random(tasks))
        Tasks.update(user, t.id, %{"revision" => t.revision, "list_id" => Enum.random(world.lists).id})

      2 ->
        l = reload(Enum.random(world.lists))
        Lists.update(user, l.id, %{"revision" => l.revision, "title" => "rename #{i}"})

      3 ->
        m = membership!(user, world.b)
        Memberships.update(user, m.id, %{"revision" => m.revision, "sidebar_position" => "a#{rem(i, 9) + 1}"})

      4 ->
        Tasks.create(user, %{"id" => UUIDv7.generate(), "list_id" => Enum.random(world.lists).id, "title" => "new #{i}"})

      5 ->
        a = reload(world.a)
        dest = if a.shared_folder_id, do: nil, else: world.folder.id
        Folders.move_list(world.ann, a.id, %{"shared_folder_id" => dest})

      6 ->
        f = reload(world.folder)
        Folders.update_shared(user, f.id, %{"revision" => f.revision, "title" => "folder #{i}"})
    end
  end

  # Stale revisions are expected under contention: reload and try again, like a client would.
  defp with_retries(fun, attempts \\ 200) do
    case fun.() do
      {:error, {:conflict, _}} when attempts > 0 -> with_retries(fun, attempts - 1)
      other -> other
    end
  end
end
