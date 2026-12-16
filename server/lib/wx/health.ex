defmodule Wx.Health do
  @moduledoc """
  `GET /_health/ok`: is the service well, not just up? 200 "ok", or 503 with one short line
  saying what's wrong, for an uptime checker to alert on. `/_health` says it's up and the
  database answers; this also looks at every machine (Wx.Status): errors in the last five
  minutes, memory, the run queue, and how long queries wait for a connection. It says what's
  wrong in words, never numbers or data, so it needs no secret.

  The limits are `config :wxnderlist, :health` (or `HEALTH_*` environment variables, see
  runtime.exs). Like `/_alerts`, the answer is worked out at most every 30 seconds (Wx.Alerts).
  """

  @defaults %{errors_5m: 20, memory_mb: 3_000, run_queue: 200, queue_ms_p95: 500}

  def limits, do: Map.merge(@defaults, Application.get_env(:wxnderlist, :health, %{}))

  @doc "`:ok`, or `{:error, [reason]}` from machines' statuses (`Wx.Status.all/0`)."
  def check(machines \\ Wx.Status.all(), limits \\ limits()) do
    reasons =
      Enum.flat_map(machines, fn m ->
        cond do
          Map.has_key?(m, :unreachable) -> ["a machine isn't answering"]
          true -> machine(m, limits)
        end
      end)
      |> Enum.uniq()

    errors = machines |> Enum.map(&Map.get(&1, :errors_5m, 0)) |> Enum.sum()
    reasons = if errors > limits.errors_5m, do: ["many errors in the last 5 minutes" | reasons], else: reasons

    if reasons == [], do: :ok, else: {:error, reasons}
  end

  defp machine(m, limits) do
    [
      m.memory_mb > limits.memory_mb && "a machine is low on memory",
      m.run_queue > limits.run_queue && "a machine is overloaded",
      get_in(m, [:db, :queue_ms, :p95]) > limits.queue_ms_p95 && "queries are waiting for the database"
    ]
    |> Enum.filter(&is_binary/1)
  end

  @doc "The answer: status and one line."
  def answer do
    case check() do
      :ok -> {200, "ok"}
      {:error, reasons} -> {503, Enum.join(reasons, "; ")}
    end
  rescue
    _ -> {503, "couldn't check"}
  end
end
