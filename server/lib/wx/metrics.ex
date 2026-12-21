defmodule Wx.Metrics do
  @moduledoc """
  Prometheus metrics on their own port, only when `METRICS_PORT` is set (Fly scrapes
  it over its private network: `[metrics]` in fly.production.toml; Fly's Grafana at
  fly-metrics.net draws them). Off otherwise: nothing to set up when self-hosting.

  What's measured (Prometheus names, from the telemetry events):

  - `wx_api_request_duration` (milliseconds, like the other times): every API request (app sockets, HTTP,
    MCP, the web), by method, resource (`tasks`, `lists`…) and status.
  - `wx_repo_query_queue_time`, `…_query_time_…`, `…_total_time_…`:
    each database query's wait for a connection, its run and both.
  - `phoenix_router_dispatch_stop_duration`: HTTP requests by route.
  - `wx_repo_query_count`: queries by the API resource that made them and their table.
  - `wx_health_duration`: answers to `/_health`, by status and who asked (`from`: `direct`, as Fly's
    own checks every 30 seconds, or `proxy`, anyone from outside). A gap or a slow one is a likely
    reason Fly started another machine.
  - `wx_errors_count`: errors (`Wx.Errors`).
  - `wx_status_sockets`, `vm_memory_total` (bytes), `vm_total_run_queue_lengths_total`,
    `vm_system_counts_process_count`.
  - `wx_emails_count`: emails sent (`Wx.Mailer.send/2`), by kind (`sign_in`, `invitation`…:
    `Wx.Mailer.kinds/0`) and result (`ok`, `error`). Sign-in codes failing stops every new account.
  - `wx_accounts_total`: accounts not deleted, by kind (`person`, `agent`, `guest`:
    `Wx.Accounts.account_kind/1`), counted once a minute; every machine counts the same
    database, so read it with `max`, not `sum`. `wx_accounts_created_count`: accounts made, by kind.
  - `wx_conflicts_count`: stale writes answered with a 409, by the kind of row (`task`, `list`…).
  - `wx_push_count`: push notifications sent, by result (`ok`, `gone`, `error`).
  - `wx_mcp_calls_count`: MCP tool calls, by tool (unknown names are `unknown`) and result (`ok`, `error`).

  Counters are named as defined (no `_total`); distributions have `_bucket`, `_sum` and `_count`.
  A counter's series only appears once it has counted something.
  """
  import Telemetry.Metrics

  @name :wx_prometheus
  @ms [1, 2, 5, 10, 25, 50, 100, 250, 500, 1_000, 2_500, 5_000, 10_000]

  @doc "The children to start: none without METRICS_PORT."
  def children do
    case Application.get_env(:wxnderlist, :metrics_port) do
      nil ->
        []

      port ->
        [
          {TelemetryMetricsPrometheus.Core, name: @name, metrics: metrics()},
          # The count of accounts: a query, so once a minute, and only where metrics are on.
          # The one poller on each machine that runs it (WxWeb.Telemetry's polls every 10 seconds).
          Supervisor.child_spec(
            {:telemetry_poller, name: :wx_accounts_poller, measurements: [{__MODULE__, :measure_accounts, []}], period: :timer.minutes(1)},
            id: :wx_accounts_poller
          ),
          # IPv6 on every address: Fly's private network is IPv6.
          {Bandit, plug: Wx.Metrics.Plug, port: port, ip: {0, 0, 0, 0, 0, 0, 0, 0}, startup_log: false,
           thousand_island_options: [transport_options: [:inet6]]}
        ]
    end
  end

  def scrape, do: TelemetryMetricsPrometheus.Core.scrape(@name)

  def metrics do
    [
      distribution("wx.api.request.duration",
        event_name: [:wx, :api, :request],
        measurement: :duration,
        unit: {:native, :millisecond},
        tags: [:method, :resource, :status],
        reporter_options: [buckets: @ms]
      ),
      distribution("wx.health.duration", event_name: [:wx, :health], unit: {:native, :millisecond}, tags: [:from, :status], reporter_options: [buckets: @ms]),
      distribution("wx.repo.query.queue_time", unit: {:native, :millisecond}, reporter_options: [buckets: @ms]),
      distribution("wx.repo.query.query_time", unit: {:native, :millisecond}, reporter_options: [buckets: @ms]),
      distribution("wx.repo.query.total_time", unit: {:native, :millisecond}, reporter_options: [buckets: @ms]),
      distribution("phoenix.router_dispatch.stop.duration", tags: [:route], unit: {:native, :millisecond}, reporter_options: [buckets: @ms]),
      # Queries by the API resource whose request made them, and the table: where the database's time goes.
      counter("wx.repo.query.count",
        event_name: [:wx, :repo, :query],
        tags: [:resource, :source],
        tag_values: fn meta -> %{resource: Process.get(:wx_api_resource) || "none", source: meta[:source] || "sql"} end
      ),
      # A write's transaction (Wx.Status.time_write/1): whole, its queries, and the time between
      # them (holding a connection while this machine works: Postgres's "idle in transaction").
      distribution("wx.write.total", event_name: [:wx, :write], measurement: :total, unit: {:native, :millisecond}, tags: [:resource], reporter_options: [buckets: @ms]),
      distribution("wx.write.between", event_name: [:wx, :write], measurement: :between, unit: {:native, :millisecond}, tags: [:resource], reporter_options: [buckets: @ms]),
      distribution("wx.write.db", event_name: [:wx, :write], measurement: :db, unit: {:native, :millisecond}, tags: [:resource], reporter_options: [buckets: @ms]),
      distribution("wx.write.queries", event_name: [:wx, :write], measurement: :queries, tags: [:resource], reporter_options: [buckets: [5, 10, 15, 20, 25, 30, 40, 60]]),
      last_value("wx.db.idle_in_transaction", event_name: [:wx, :db], measurement: :idle_in_transaction),
      counter("wx.errors.count"),
      counter("wx.emails.count", event_name: [:wx, :email, :sent], tags: [:kind, :result]),
      last_value("wx.accounts.total", event_name: [:wx, :accounts], measurement: :total, tags: [:kind]),
      counter("wx.accounts.created.count", event_name: [:wx, :accounts, :created], tags: [:kind]),
      counter("wx.conflicts.count", event_name: [:wx, :api, :conflict], tags: [:resource]),
      counter("wx.push.count", event_name: [:wx, :push, :sent], tags: [:result]),
      counter("wx.mcp.calls.count", event_name: [:wx, :mcp, :call], tags: [:tool, :result]),
      last_value("wx.status.sockets"),
      last_value("vm.memory.total", unit: :byte),
      last_value("vm.total_run_queue_lengths.total"),
      last_value("vm.system_counts.process_count")
    ]
  end

  @doc false
  # Polled once a minute (children/0). Never raises, like measure/0.
  def measure_accounts do
    for {kind, n} <- Wx.Accounts.counts(), do: :telemetry.execute([:wx, :accounts], %{total: n}, %{kind: kind})
    :ok
  rescue
    _ -> :ok
  end

  @doc false
  # Polled every 10 seconds (WxWeb.Telemetry). It must never raise: telemetry_poller stops
  # calling a measurement that failed once.
  def measure do
    :telemetry.execute([:wx, :status], %{sockets: Wx.Status.sockets()}, %{})
    if n = Wx.Status.idle_in_transaction(), do: :telemetry.execute([:wx, :db], %{idle_in_transaction: n}, %{})
  rescue
    _ -> :ok
  end
end

defmodule Wx.Metrics.Plug do
  @moduledoc false
  @behaviour Plug
  import Plug.Conn

  def init(opts), do: opts

  def call(%Plug.Conn{method: "GET", path_info: ["metrics"]} = conn, _opts) do
    conn |> put_resp_content_type("text/plain") |> send_resp(200, Wx.Metrics.scrape())
  end

  def call(conn, _opts), do: send_resp(conn, 404, "not found")
end
