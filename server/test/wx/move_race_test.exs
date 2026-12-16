defmodule Wx.MoveRaceTest do
  @moduledoc """
  Adding to a to-do while someone moves it, on two real connections (the usual
  test sandbox shares one). It commits, so it empties the test database after.
  """
  use ExUnit.Case, async: false

  import Ecto.Query
  import Wx.SyncHelpers
  alias Ecto.Adapters.SQL.Sandbox
  alias Wx.{ListItems, Repo, Task, Tasks, UUIDv7}

  setup do
    on_exit(fn ->
      true = Repo.config()[:database] =~ "test"
      Sandbox.unboxed_run(Repo, fn -> Repo.query!("TRUNCATE users, roots CASCADE") end)
    end)
  end

  test "a comment added during a move ends up in the to-do's new list" do
    Sandbox.unboxed_run(Repo, fn ->
      ann = user!("ann")
      from = list!(ann, "From")
      to = list!(ann, "To")
      task = task!(ann, from, "Bike")
      test = self()

      # A move that has the to-do and hasn't committed yet.
      mover =
        Elixir.Task.async(fn ->
          Sandbox.unboxed_run(Repo, fn ->
            Repo.transaction(fn ->
              {:ok, _} = Tasks.update(ann, task.id, %{"revision" => task.revision, "list_id" => to.id})
              send(test, :moved)
              receive do: (:commit -> :ok)
            end)
          end)
        end)

      assert_receive :moved, 5_000

      comment =
        Elixir.Task.async(fn ->
          Sandbox.unboxed_run(Repo, fn ->
            ListItems.create(ann, :comment, %{"id" => UUIDv7.generate(), "task_id" => task.id, "text" => "hello"})
          end)
        end)

      Process.sleep(300)
      send(mover.pid, :commit)
      {:ok, _} = Elixir.Task.await(mover)
      assert {:ok, _} = Elixir.Task.await(comment)

      assert Repo.get!(Task, task.id).list_id == to.id
      assert [to.id] == Repo.all(from c in Wx.Comment, where: c.task_id == ^task.id, select: c.list_id)
    end)
  end
end
