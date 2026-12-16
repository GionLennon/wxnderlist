defmodule Wx.RootRevisions do
  @moduledoc """
  Every root's latest revision, in memory, so GET /root can answer "unchanged"
  without the database: an app sends the revision it holds (`since`), and if
  it's the latest, there's nothing to walk.

  That's most of what a deploy is: every app connects again within seconds and
  asks for its root, and almost none has anything new.

  Kept right:

    * Loaded in one query at boot, after subscribing, so a fresh machine
      knows every root before the first app connects again.
    * Raised by every committed write (`Wx.Sync.Result.transact/2` publishes
      the bump's own revisions) on every machine of the cluster, through PubSub.
    * Only ever raised (revisions only go up), so the order things arrive in
      doesn't matter.
    * A bump outside a write it can see (deleting an account) forgets those
      roots: unknown goes to the database.

  "Unchanged" is only answered when `since` equals what's here, so a value
  that's ahead (a write that later rolled back) only costs a database read; a
  value behind is what must never happen, and every root bump either
  publishes or forgets.
  """

  use GenServer
  import Ecto.Query

  @table __MODULE__
  @topic "wx:root_revisions"

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "The latest revision of this root, or nil when it isn't known here."
  def get(root_id) do
    case :ets.lookup(@table, root_id) do
      [{_, revision}] -> revision
      [] -> nil
    end
  rescue
    ArgumentError -> nil
  end

  @doc "Roots a write just committed at these revisions (`[{root_id, revision}]`), on every machine."
  def committed([]), do: :ok
  def committed(pairs), do: Phoenix.PubSub.broadcast(Wx.PubSub, @topic, {:root_revisions, pairs})

  @doc "Roots bumped where the new revision isn't known: ask the database for them."
  def forget([]), do: :ok
  def forget(root_ids), do: Phoenix.PubSub.broadcast(Wx.PubSub, @topic, {:forget_roots, root_ids})

  @impl true
  def init(opts) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    Phoenix.PubSub.subscribe(Wx.PubSub, @topic)
    if Keyword.get(opts, :load, true), do: {:ok, nil, {:continue, :load}}, else: {:ok, nil}
  end

  @impl true
  def handle_continue(:load, state) do
    Wx.Repo.all(from r in Wx.Root, select: {r.id, r.revision}) |> raise_to()
    {:noreply, state}
  end

  @impl true
  def handle_info({:root_revisions, pairs}, state) do
    raise_to(pairs)
    {:noreply, state}
  end

  def handle_info({:forget_roots, ids}, state) do
    Enum.each(ids, &:ets.delete(@table, &1))
    {:noreply, state}
  end

  # Only this process writes, so a lookup and an insert can't interleave with another.
  defp raise_to(pairs) do
    for {id, revision} <- pairs do
      case :ets.lookup(@table, id) do
        [{_, known}] when known >= revision -> :ok
        _ -> :ets.insert(@table, {id, revision})
      end
    end
  end
end
