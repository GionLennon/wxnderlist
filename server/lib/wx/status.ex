defmodule Wx.Status do
  @moduledoc """
  How a running server is doing, for `GET /_status` (behind `STATUS_TOKEN`) and
  Prometheus (`Wx.Metrics`): per machine, its memory, processes, run queue,
  scheduler use, sockets, the database pool (how long queries waited for a
  connection, and ran, over the last minute) and its recent errors (`Wx.Errors`).

  Queue time is the number to watch: when every pooled connection is busy,
  queries wait, and past Ecto's queue limits they fail (a 500).
  """
  use GenServer

  @table :wx_status_queries
  @writes :wx_status_writes
  @write_ring 2_048
  # The last this-many queries (a ring), each with when it ran, for the times' percentiles. How
  # many ran is counted apart, per second (a busy minute has more than the ring holds).
  @ring 4_096

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, write_concurrency: true])
    :ets.insert(@table, {:next, 0})
    :ets.new(@writes, [:named_table, :public, :set, write_concurrency: true])
    :ets.insert(@writes, {:next, 0})
    :telemetry.attach("wx-status-queries", [:wx, :repo, :query], &__MODULE__.query/4, nil)
    {:ok, nil}
  end

  @impl true
  def terminate(_reason, _state), do: :telemetry.detach("wx-status-queries")

  @doc false
  def query(_event, measurements, _meta, _config) do
    slot = :ets.update_counter(@table, :next, {2, 1, @ring - 1, 0})
    ms = fn key -> System.convert_time_unit(Map.get(measurements, key) || 0, :native, :microsecond) / 1000 end
    now = System.monotonic_time(:millisecond)
    :ets.insert(@table, {slot, now, ms.(:queue_time), ms.(:query_time)})
    :ets.update_counter(@table, {:second, div(now, 1000)}, 1, {{:second, 0}, 0})

    # Inside a write being timed (time_write/1): its queries, their time, and its wait for a connection.
    case Process.get(:wx_write_timing) do
      {n, db, wait} -> Process.put(:wx_write_timing, {n + 1, db + t(measurements, :query_time) + t(measurements, :decode_time), wait + t(measurements, :queue_time)})
      nil -> :ok
    end
  rescue
    _ -> :ok
  end

  defp t(measurements, key), do: Map.get(measurements, key) || 0

  @doc """
  Runs a write's transaction and times it: the whole of it, the time its queries took (sent,
  run and answered), the wait for a connection, and the rest, the time between queries, when
  the transaction holds a connection while this machine works (Postgres sees "idle in
  transaction"). That last one is the number to drive down. Sent to Prometheus
  (`[:wx, :write]`, by API resource) and kept for `GET /_status`.
  """
  def time_write(fun) do
    outer = Process.get(:wx_write_timing)
    Process.put(:wx_write_timing, {0, 0, 0})
    started = System.monotonic_time()

    try do
      fun.()
    after
      total = System.monotonic_time() - started
      {queries, db, wait} = Process.get(:wx_write_timing)
      if outer, do: Process.put(:wx_write_timing, outer), else: Process.delete(:wx_write_timing)
      record_write(total, db, wait, queries)
    end
  end

  defp record_write(total, db, wait, queries) do
    ms = &(System.convert_time_unit(&1, :native, :microsecond) / 1000)
    between = max(total - db - wait, 0)
    measurements = %{total: total, db: db, wait: wait, between: between, queries: queries}
    :telemetry.execute([:wx, :write], measurements, %{resource: Process.get(:wx_api_resource) || "none"})
    slot = :ets.update_counter(@writes, :next, {2, 1, @write_ring - 1, 0})
    now = System.monotonic_time(:millisecond)
    :ets.insert(@writes, {slot, now, ms.(total), ms.(between), queries})
    :ets.update_counter(@writes, {:second, div(now, 1000)}, 1, {{:second, 0}, 0})
  rescue
    _ -> :ok
  end

  @doc "This machine, now."
  def local do
    {uptime_ms, _} = :erlang.statistics(:wall_clock)
    repo = Wx.Repo.config()
    since = DateTime.utc_now() |> DateTime.add(-300, :second)
    errors = Wx.Errors.recent(since)

    %{
      node: node(),
      commit: Wx.Build.commit(),
      uptime_s: div(uptime_ms, 1000),
      memory_mb: div(:erlang.memory(:total), 1_048_576),
      processes: length(Process.list()),
      run_queue: :erlang.statistics(:total_run_queue_lengths),
      scheduler_pct: scheduler_pct(),
      sockets: sockets(),
      db: Map.merge(%{pool_size: repo[:pool_size], idle_in_transaction: idle_in_transaction()}, queries()),
      writes: writes(),
      errors_5m: Enum.sum(Enum.map(errors, & &1.count)),
      errors: Enum.take(errors, 10)
    }
  end

  @doc "Every machine in the cluster (one that doesn't answer in 5 seconds says so)."
  def all do
    others =
      Node.list()
      |> Enum.zip(:erpc.multicall(Node.list(), __MODULE__, :local, [], 5_000))
      |> Enum.map(fn
        {_node, {:ok, status}} -> status
        {node, {kind, reason}} -> %{node: node, unreachable: "#{kind}: #{inspect(reason, limit: 5)}"}
      end)

    [local() | others]
  end

  @doc "Sockets open on this machine (apps; the web's LiveViews aren't counted)."
  def sockets do
    # 0 before the registry has started (the poller's first look can come first).
    if Process.whereis(Wx.Online) == nil, do: 0, else: sockets_open()
  end

  defp sockets_open do
    Wx.Online |> :pg.which_groups() |> Enum.reduce(0, &(&2 + length(:pg.get_local_members(Wx.Online, &1))))
  end

  @doc "The p95 wait for a database connection over the last minute, in ms, of how many queries, and how long this machine has been up (`Wx.Alerts`)."
  def queue do
    {uptime_ms, _} = :erlang.statistics(:wall_clock)
    now = queries()
    %{p95_ms: now.queue_ms.p95, queries: now.queries_1m, uptime_s: div(uptime_ms, 1000)}
  end

  # Queries in the last minute: how many, and their queue and run times (p50, p95, max).
  defp queries do
    now = System.monotonic_time(:millisecond)
    recent = :ets.select(@table, [{{:"$1", :"$2", :"$3", :"$4"}, [{:is_integer, :"$1"}, {:>=, :"$2", now - 60_000}], [{{:"$3", :"$4"}}]}])
    {queue, run} = Enum.unzip(recent)
    second = div(now, 1000)
    :ets.select_delete(@table, [{{{:second, :"$1"}, :_}, [{:<, :"$1", second - 60}], [true]}])
    count = :ets.select(@table, [{{{:second, :"$1"}, :"$2"}, [{:>=, :"$1", second - 60}, {:<, :"$1", second}], [:"$2"]}]) |> Enum.sum()
    # Times: of the last minute's queries, or the latest @ring when there were more.
    %{queries_1m: count, queue_ms: summary(queue), query_ms: summary(run)}
  end

  # Writes in the last minute (or the latest @write_ring): how many, their whole time, the time
  # between their queries (holding a connection, not querying), and queries each.
  defp writes do
    now = System.monotonic_time(:millisecond)
    recent = :ets.select(@writes, [{{:"$1", :"$2", :"$3", :"$4", :"$5"}, [{:is_integer, :"$1"}, {:>=, :"$2", now - 60_000}], [{{:"$3", :"$4", :"$5"}}]}])
    {total, between, queries} = Enum.reduce(recent, {[], [], []}, fn {t, b, q}, {ts, bs, qs} -> {[t | ts], [b | bs], [q * 1.0 | qs]} end)
    second = div(now, 1000)
    :ets.select_delete(@writes, [{{{:second, :"$1"}, :_}, [{:<, :"$1", second - 60}], [true]}])
    count = :ets.select(@writes, [{{{:second, :"$1"}, :"$2"}, [{:>=, :"$1", second - 60}, {:<, :"$1", second}], [:"$2"]}]) |> Enum.sum()
    # Times: of the last minute's writes, or the latest @write_ring when there were more.
    %{count_1m: max(count, length(recent)), total_ms: summary(total), between_ms: summary(between), queries: summary(queries)}
  end

  @doc "Connections Postgres sees as idle in a transaction (holding it, waiting for this or another machine), now."
  def idle_in_transaction do
    %{rows: [[n]]} = Wx.Repo.query!("SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND state = 'idle in transaction'")
    n
  rescue
    _ -> nil
  end

  defp summary([]), do: %{p50: 0, p95: 0, max: 0}

  defp summary(values) do
    sorted = Enum.sort(values)
    at = fn p -> Enum.at(sorted, min(length(sorted) - 1, trunc(p * length(sorted)))) |> Float.round(1) end
    %{p50: at.(0.5), p95: at.(0.95), max: sorted |> List.last() |> Float.round(1)}
  end

  # Scheduler use over the last half second, in percent: the normal schedulers only (one a CPU),
  # the ones that run Elixir code. 100 is every CPU busy. (The total would
  # average in the dirty schedulers, which are mostly idle.)
  defp scheduler_pct do
    sample = :scheduler.sample()
    Process.sleep(500)

    normal = for {:normal, _id, value, _} <- :scheduler.utilization(sample), do: value
    if normal == [], do: nil, else: Float.round(Enum.sum(normal) / length(normal) * 100, 1)
  rescue
    _ -> nil
  end
end
