defmodule Wx.StatusTest do
  # Wx.Errors and Wx.Status are one per machine (named tables): not async.
  use WxWeb.ConnCase, async: false

  import Wx.SyncHelpers
  require Logger

  setup do
    Wx.Errors.clear()
    on_exit(fn -> Application.delete_env(:wxnderlist, :status_token) end)
    :ok
  end

  describe "Wx.Errors" do
    test "keeps the first line and our frames, counts repeats as one kind, and gives each a reference" do
      for id <- [Ecto.UUID.generate(), Ecto.UUID.generate()] do
        try do
          raise ArgumentError, "no list #{id} for ann@example.com's secret plans\nsecond line with more"
        rescue
          e -> send(self(), {:ref, Wx.Errors.record(:error, e, __STACKTRACE__, "socket PUT tasks")})
        end
      end

      assert_received {:ref, first}
      assert_received {:ref, second}
      assert first != second
      assert [row] = Wx.Errors.recent()
      assert row.count == 2
      assert row.where == "socket PUT tasks"
      assert row.refs == [second, first]
      assert row.message =~ "** (ArgumentError) no list"
      refute row.message =~ "second line"
      assert Enum.all?(row.frames, &String.starts_with?(&1, "lib/wx") or String.starts_with?(&1, "test/"))
    end

    test "hears logged errors, but not ones recorded already, nor warnings" do
      Logger.error("Postgrex failed to connect: timeout")
      Logger.error("ref abc: counted already", wx_recorded: true)
      Logger.warning("just a warning")
      assert [%{message: "Postgrex failed to connect: timeout", count: 1}] = Wx.Errors.recent()
    end

    test "a crashed process: only its exception, not the state it held" do
      {:ok, pid} = Agent.start(fn -> %{private: "people's words"} end)
      ref = Process.monitor(pid)
      Agent.cast(pid, fn _ -> raise "boom" end)
      assert_receive {:DOWN, ^ref, :process, ^pid, _}
      Process.sleep(50)
      messages = Enum.map(Wx.Errors.recent(), & &1.message)
      assert Enum.any?(messages, &(&1 =~ "(RuntimeError) boom")), inspect(messages)
      refute Enum.any?(messages, &(&1 =~ "people's words"))
    end
  end

  describe "GET /_status" do
    test "not found without the token, or with another", %{conn: conn} do
      assert conn |> get("/_status") |> response(404)
      Application.put_env(:wxnderlist, :status_token, "right")
      assert build_conn() |> put_req_header("authorization", "Bearer wrong") |> get("/_status") |> response(404)
      assert build_conn() |> get("/_status") |> response(404)
    end

    test "each machine: the database's queue and query times, sockets, errors", %{conn: _conn} do
      Application.put_env(:wxnderlist, :status_token, "right")
      ann = user!("ann")
      _ = list!(ann, "Trip")
      Logger.error("something broke")
      # Queries are counted by the second, up to the last whole one.
      Process.sleep(1_000 - Integer.mod(System.monotonic_time(:millisecond), 1_000) + 5)
      body = build_conn() |> put_req_header("authorization", "Bearer right") |> get("/_status") |> json_response(200)
      assert [machine] = body["machines"]
      assert machine["db"]["pool_size"] > 0
      assert machine["db"]["queries_1m"] > 0
      assert %{"p50" => _, "p95" => _, "max" => _} = machine["db"]["queue_ms"]
      assert is_integer(machine["sockets"])
      # Another process may log an error meanwhile (a busy Postgres refusing a connection).
      assert machine["errors_5m"] >= 1
      assert Enum.any?(machine["errors"], &(&1["message"] == "something broke"))
    end
  end

  describe "a write's time (Wx.Status.time_write/1)" do
    test "a write is timed: its queries counted, and the time between them is the rest" do
      ann = user!("ann")
      list = list!(ann, "Trip")
      ref = :telemetry_test.attach_event_handlers(self(), [[:wx, :write]])

      Process.put(:wx_api_resource, "POST tasks")
      {_, counted} = count_queries(fn -> task!(ann, list, "Tickets") end)
      Process.delete(:wx_api_resource)

      assert_received {[:wx, :write], ^ref, m, %{resource: "POST tasks"}}
      # Every query of the write ran inside its transaction (begin and commit included).
      assert m.queries == counted
      assert m.queries > 2
      assert m.total >= m.db + m.wait
      assert m.between == m.total - m.db - m.wait
      :telemetry.detach(ref)
    end

    test "a write inside a timed write is timed on its own; the outer one goes on counting" do
      result =
        Wx.Status.time_write(fn ->
          Wx.Repo.query!("SELECT 1")
          Wx.Status.time_write(fn -> Wx.Repo.query!("SELECT 2") end)
          Wx.Repo.query!("SELECT 3")
          :done
        end)

      assert result == :done
      refute Process.get(:wx_write_timing)
    end

    test "GET /_status shows the last minute's writes and the connections idle in a transaction" do
      ann = user!("ann")
      list!(ann, "Trip")
      status = Wx.Status.local()
      assert status.writes.count_1m >= 1
      assert status.writes.queries.max >= 3
      assert Map.has_key?(status.writes, :between_ms)
      assert is_integer(status.db.idle_in_transaction)
    end
  end

  describe "Wx.Metrics" do
    test "off without METRICS_PORT" do
      assert Wx.Metrics.children() == []
    end

    test "API requests, queries and errors in Prometheus's format" do
      # start_async: false: every metric is counting before anything happens below.
      start_supervised!({TelemetryMetricsPrometheus.Core, name: :wx_prometheus, metrics: Wx.Metrics.metrics(), start_async: false})
      ann = user!("ann")
      list = list!(ann, "Trip")
      assert {:ok, _} = Wx.Api.Router.request("GET", "tasks", %{"list_id" => list.id}, ann)
      assert {:error, 404, _} = Wx.Api.Router.request("GET", "nowhere", %{}, ann)
      # Noted directly: the logger path has its own test above.
      Wx.Errors.note_log("counted")
      scraped = Wx.Metrics.scrape()
      assert scraped =~ ~s(wx_api_request_duration_count{method="GET",resource="tasks",status="200"} 1)
      assert scraped =~ ~s(resource="nowhere",status="404")
      assert scraped =~ "wx_repo_query_queue_time_bucket"
      # At least this one: a process another test left behind may log an error meanwhile.
      assert scraped =~ ~r/wx_errors_count [1-9]/
    end
  end

  test "a write the database broke off is a 503 to send again; an unknown reason a 500 with a ref, recorded by name only" do
    Wx.Errors.clear()
    assert {:error, 503, %{error: "busy"}} = Wx.Api.Router.error_reply(:rollback)

    assert {:error, 500, %{error: "server_error", ref: ref}} =
             Wx.Api.Router.error_reply({:surprise, %{title: "my secret to-do"}})

    assert [%{message: message, refs: refs}] = Wx.Errors.recent(DateTime.add(DateTime.utc_now(), -60))
    assert message =~ ":surprise"
    refute message =~ "secret"
    assert ref in refs

    assert {:error, 500, _} = Wx.Api.Router.error_reply(["a", "list"])
    assert {:error, 500, _} = Wx.Api.Router.error_reply(%URI{host: "secret.example"})
    refute Enum.any?(Wx.Errors.recent(DateTime.add(DateTime.utc_now(), -60)), &(&1.message =~ "secret"))
  end
end
