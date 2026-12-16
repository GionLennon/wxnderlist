defmodule Wx.Sync.Result do
  @moduledoc """
  What a successful write returns.

    * `value` - the main entity, sent back to the caller
    * `changes` - every entity row written (sent to affected users as live updates)
    * `users` - ids of users whose roots were bumped
    * `private` - other rows each belonging to one person (reminders carried to a
      repeat's next to-do, or following a due date): sent live to their owner only,
      never to anyone else and never in the reply
    * `revisions` - every row the write bumped, with its new revision
      (`Wx.Sync.Tree.bumped/0`), filled in by `transact/1`
  """

  require Logger

  defstruct value: nil, changes: [], users: [], revisions: %{}, private: []

  @retries 3

  @doc """
  Runs `fun` in a transaction. `fun` returns `%Result{}` or `{:error, reason}`.

  The global lock order keeps deadlocks rare, but Postgres can still find one
  through implicit locks (unique-index checks, say). It aborts one of the
  transactions; nothing was written, so it's safe to run it again.
  """
  def transact(fun, attempt \\ 1) do
    fun
    |> transaction()
    |> tap(fn
      {:ok, %__MODULE__{revisions: bumped}} ->
        Wx.RootRevisions.committed(for {{Wx.Root, id}, %{revision: r}} <- bumped, do: {id, r})
      _ -> :ok
    end)
  rescue
    e in Postgrex.Error ->
      if e.postgres[:code] in [:deadlock_detected, :serialization_failure] and attempt < @retries do
        Logger.warning("retrying a write after #{e.postgres[:code]} (attempt #{attempt})")
        Process.sleep(:rand.uniform(20 * attempt))
        transact(fun, attempt + 1)
      else
        reraise e, __STACKTRACE__
      end

    # The same create twice at once (a retry while the first is still being written): both find
    # no row, and the second's insert waits for the first's, then clashes on the id. Run it
    # again: it finds the row now, and answers as for any retried create.
    e in Ecto.ConstraintError ->
      if e.type == :unique and String.ends_with?(e.constraint, "_pkey") and attempt < @retries and not Wx.Repo.in_transaction?() do
        Logger.warning("retrying a create that arrived twice at once (#{e.constraint})")
        transact(fun, attempt + 1)
      else
        reraise e, __STACKTRACE__
      end
  end

  defp transaction(fun), do: Wx.Status.time_write(fn -> run_transaction(fun) end)

  defp run_transaction(fun) do
    Wx.Repo.transaction(fn ->
      case Wx.Sync.Tree.collect_bumped(fun) do
        {%__MODULE__{} = result, bumped} ->
          # History for people (not sync): snapshots of what this write changed.
          Wx.History.record(result.changes, Process.get(:wx_actor))
          %{result | revisions: bumped}
        {{:error, reason}, _} -> Wx.Repo.rollback(reason)
      end
    end)
  end
end
