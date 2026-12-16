defmodule Wx.Sync.DuplicateCreateTest do
  # The same create twice at once, as real concurrent transactions outside the SQL sandbox (two
  # requests racing past the "is it there?" check). Its own module, so its sandbox switching
  # never overlaps Wx.Sync.ConcurrencyTest's.
  use ExUnit.Case, async: false

  import Wx.SyncHelpers
  alias Wx.{Repo, UUIDv7}

  @tables ~w(subtasks tasks list_memberships lists api_tokens users roots)

  setup do
    Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)

    on_exit(fn ->
      Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
      Repo.query!("TRUNCATE #{Enum.join(@tables, ", ")} CASCADE")
      Ecto.Adapters.SQL.Sandbox.mode(Repo, :manual)
    end)

    :ok
  end

  # A retry sent while the first try is still being written: both find no row, and the second's
  # insert clashes on the id. Both get the subtask back, and there's one.
  test "the same create twice at once answers both with the row" do
    ann = user!("ann")
    list = list!(ann, "A")
    task = task!(ann, list, "T")

    for _ <- 1..30 do
      id = UUIDv7.generate()
      params = %{"id" => id, "task_id" => task.id, "title" => "Twice", "position" => "a0"}
      replies = [1, 2] |> Task.async_stream(fn _ -> Wx.ListItems.create(ann, :subtask, params) end, max_concurrency: 2) |> Enum.map(fn {:ok, r} -> r end)
      assert [{:ok, %{value: %{id: ^id}}}, {:ok, %{value: %{id: ^id}}}] = replies
    end

    assert Repo.aggregate(Wx.Subtask, :count) == 30
  end
end
