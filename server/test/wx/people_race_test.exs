defmodule Wx.PeopleRaceTest do
  @moduledoc "Two admins stepping down at once leave one, in real transactions (as sync/concurrency_test.exs)."
  use ExUnit.Case, async: false
  import Wx.SelfHostedHelpers
  alias Wx.{People, Repo}

  setup do
    Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
    self_host()

    on_exit(fn ->
      Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
      %{rows: rows} = Repo.query!("SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'schema_migrations'")
      Repo.query!("TRUNCATE #{Enum.map_join(rows, ", ", fn [t] -> ~s("#{t}") end)} CASCADE")
      Ecto.Adapters.SQL.Sandbox.mode(Repo, :manual)
    end)
  end

  test "however they go, the server keeps an admin" do
    for round <- 1..10 do
      [a, b] = for n <- ["Ann#{round}", "Ben#{round}"], do: admin!(n)
      leave = if rem(round, 2) == 0, do: &People.set_admin(:command_line, &1.id, false), else: &Wx.Accounts.delete_account/1
      results = [a, b] |> Enum.map(&Task.async(fn -> leave.(&1) end)) |> Task.await_many(30_000)
      assert Enum.sort(Enum.map(results, &(&1 == :ok))) == [false, true]
      assert People.any_admin?()
      # Only this round's two count in the next.
      Repo.update_all(Wx.User, set: [server_admin: false])
    end
  end
end
