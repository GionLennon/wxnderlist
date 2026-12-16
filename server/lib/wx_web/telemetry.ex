defmodule WxWeb.Telemetry do
  @moduledoc "Measures what isn't an event of its own every 10 seconds (`Wx.Metrics.measure/0`)."
  use Supervisor

  def start_link(arg), do: Supervisor.start_link(__MODULE__, arg, name: __MODULE__)

  @impl true
  def init(_arg) do
    Supervisor.init([{:telemetry_poller, measurements: [{Wx.Metrics, :measure, []}], period: 10_000}], strategy: :one_for_one)
  end
end
