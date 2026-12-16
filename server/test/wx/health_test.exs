defmodule Wx.HealthTest do
  use WxWeb.ConnCase, async: true

  defp machine(overrides \\ %{}) do
    Map.merge(%{memory_mb: 400, run_queue: 0, errors_5m: 0, db: %{queue_ms: %{p95: 0.2}}}, overrides)
  end

  @limits %{errors_5m: 20, memory_mb: 3_000, run_queue: 200, queue_ms_p95: 500}

  test "well: ok" do
    assert Wx.Health.check([machine(), machine()], @limits) == :ok
    # A couple of errors don't page anyone.
    assert Wx.Health.check([machine(%{errors_5m: 2})], @limits) == :ok
  end

  test "what's wrong, in words, never numbers" do
    assert {:error, ["many errors in the last 5 minutes"]} = Wx.Health.check([machine(%{errors_5m: 15}), machine(%{errors_5m: 10})], @limits)
    assert {:error, ["a machine is low on memory"]} = Wx.Health.check([machine(%{memory_mb: 3_500})], @limits)
    assert {:error, ["a machine is overloaded"]} = Wx.Health.check([machine(%{run_queue: 900})], @limits)
    assert {:error, ["queries are waiting for the database"]} = Wx.Health.check([machine(%{db: %{queue_ms: %{p95: 800.0}}})], @limits)
    assert {:error, ["a machine isn't answering"]} = Wx.Health.check([machine(), %{node: :other, unreachable: "timeout"}], @limits)
    {:error, reasons} = Wx.Health.check([machine(%{memory_mb: 3_500, run_queue: 900})], @limits)
    assert length(reasons) == 2 and Enum.all?(reasons, &(not (&1 =~ ~r/\d/)))
  end

  test "GET /_health/ok answers without a secret, and tells no one to keep it", %{conn: conn} do
    conn = get(conn, "/_health/ok")
    assert conn.status in [200, 503]
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    if conn.status == 200, do: assert(conn.resp_body == "ok")
  end
end
