defmodule Wx.MetricsTest do
  # Telemetry handlers are global: run alone, so only this test's events arrive.
  use Wx.DataCase, async: false

  use Oban.Testing, repo: Wx.Repo
  import Wx.SyncHelpers
  alias Wx.Api.Router
  alias Wx.{Accounts, Push}

  @events [
    [:wx, :email, :sent],
    [:wx, :accounts],
    [:wx, :accounts, :created],
    [:wx, :api, :conflict],
    [:wx, :push, :sent],
    [:wx, :mcp, :call]
  ]

  setup do
    test = self()
    id = "metrics-test-#{System.unique_integer([:positive])}"
    :telemetry.attach_many(id, @events, fn event, measurements, meta, _ -> send(test, {:event, event, measurements, meta}) end, nil)
    on_exit(fn -> :telemetry.detach(id) end)
    :ok
  end

  defmodule Down do
    @moduledoc false
    use Swoosh.Adapter
    def deliver(_email, _config), do: {:error, :down}
  end

  defp with_mailer(adapter, fun) do
    before = Application.get_env(:wxnderlist, Wx.Mailer)
    Application.put_env(:wxnderlist, Wx.Mailer, Keyword.put(before, :adapter, adapter))

    try do
      fun.()
    after
      Application.put_env(:wxnderlist, Wx.Mailer, before)
    end
  end

  defp email_jobs do
    for job <- all_enqueued(worker: Wx.Notify.EmailJob) do
      perform_job(Wx.Notify.EmailJob, job.args)
      Wx.Repo.delete!(job)
    end
  end

  describe "emails" do
    test "a sign-in code sent is ok; a mailer that's down is an error" do
      {:ok, _} = Wx.SignIn.start("metrics-#{System.unique_integer([:positive])}@example.com", ip: {10, 0, 0, 1})
      assert_received {:event, [:wx, :email, :sent], %{count: 1}, %{kind: "sign_in", result: "ok"}}

      with_mailer(Down, fn ->
        {:ok, _} = Wx.SignIn.start("metrics-#{System.unique_integer([:positive])}@example.com", ip: {10, 0, 0, 2})
      end)

      assert_received {:event, [:wx, :email, :sent], %{count: 1}, %{kind: "sign_in", result: "error"}}
    end

    test "an invitation, and a comment's notification, by their own kinds" do
      ann = user!("ann")
      bob = user!("bob")
      list = list!(ann, "Trip")
      {:ok, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "email" => bob.email, "role" => "editor"}, ann)
      email_jobs()
      assert_received {:event, [:wx, :email, :sent], _, %{kind: "invitation", result: "ok"}}

      cat = user!("cat")
      share!(ann, list, cat)
      task = task!(cat, list, "Tent")
      {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "socks?"}, ann)
      email_jobs()
      assert_received {:event, [:wx, :email, :sent], _, %{kind: "notification", result: "ok"}}
    end

    test "only the fixed kinds are accepted" do
      assert_raise FunctionClauseError, fn -> Wx.Mailer.send(Wx.Emails.test("a@example.com"), "anything") end
    end
  end

  describe "accounts" do
    test "made, by kind" do
      ann = user!("ann")
      assert_received {:event, [:wx, :accounts, :created], %{count: 1}, %{kind: "person"}}

      {:ok, %{user: _}} = Wx.Guests.create({10, 9, 9, 9})
      assert_received {:event, [:wx, :accounts, :created], %{count: 1}, %{kind: "guest"}}

      {:ok, _} = Wx.Agents.create_identity(ann, "Helper", "claude")
      assert_received {:event, [:wx, :accounts, :created], %{count: 1}, %{kind: "agent"}}
    end

    test "the total counts people, agents and guests apart, and not deleted accounts" do
      before = Accounts.counts()
      ann = user!("ann")
      gone = user!("gone")
      {:ok, _} = Wx.Guests.create({10, 9, 9, 8})
      {:ok, _} = Wx.Agents.create_identity(ann, "Helper", "claude")
      :ok = with({:ok, _} <- Accounts.delete_account(gone), do: :ok)

      assert Accounts.counts() == %{"person" => before["person"] + 1, "guest" => before["guest"] + 1, "agent" => before["agent"] + 1}

      Wx.Metrics.measure_accounts()
      assert_received {:event, [:wx, :accounts], %{total: n}, %{kind: "person"}}
      assert n == before["person"] + 1
      assert_received {:event, [:wx, :accounts], _, %{kind: "agent"}}
      assert_received {:event, [:wx, :accounts], _, %{kind: "guest"}}
    end
  end

  test "a stale write's 409, by the kind of row" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    task = task!(ann, list, "Tent")
    {:ok, _} = Router.call("PUT", "tasks/#{task.id}", %{"revision" => task.revision, "title" => "Tent!"}, ann)
    assert {:error, 409, _} = Router.call("PUT", "tasks/#{task.id}", %{"revision" => task.revision, "title" => "Tents"}, ann)
    assert_received {:event, [:wx, :api, :conflict], %{count: 1}, %{resource: "task"}}

    assert {:error, 409, _} = Router.call("PUT", "lists/#{list.id}", %{"revision" => list.revision - 1, "title" => "Trips"}, ann)
    assert_received {:event, [:wx, :api, :conflict], %{count: 1}, %{resource: "list"}}
  end

  test "pushes by result: ok, gone, error" do
    Push.Fake.on()
    on_exit(&Push.Fake.off/0)
    ann = user!("ann")
    token_id = Push.api_token_id(:crypto.hash(:sha256, Accounts.issue_token(ann)))

    for prefix <- ~w(0a dead bad0) do
      :ok = Push.register(ann, token_id, %{"token" => prefix <> Base.encode16(:crypto.strong_rand_bytes(30), case: :lower), "platform" => "ios", "environment" => "sandbox", "bundle_id" => "app.wxlist"})
      :ok = Push.send_now(ann.id, %{kind: "machines", title: "t", body: "b", task_id: nil, list_id: nil, thread: "t", collapse: "t"})
      Push.devices(ann.id) |> Enum.each(&Wx.Repo.delete!/1)
    end

    assert_received {:event, [:wx, :push, :sent], %{count: 1}, %{result: "ok"}}
    assert_received {:event, [:wx, :push, :sent], %{count: 1}, %{result: "gone"}}
    assert_received {:event, [:wx, :push, :sent], %{count: 1}, %{result: "error"}}
  end

  test "MCP calls by tool and result; a name that isn't a tool is unknown" do
    ann = user!("ann")
    call = fn name, args -> Wx.MCP.handle(%{"jsonrpc" => "2.0", "id" => 1, "method" => "tools/call", "params" => %{"name" => name, "arguments" => args}}, ann) end

    call.("lists", %{})
    assert_received {:event, [:wx, :mcp, :call], %{count: 1}, %{tool: "lists", result: "ok"}}

    call.("task", %{"task" => Wx.UUIDv7.generate()})
    assert_received {:event, [:wx, :mcp, :call], %{count: 1}, %{tool: "task", result: "error"}}

    call.("drop tables; " <> String.duplicate("x", 50), %{})
    assert_received {:event, [:wx, :mcp, :call], %{count: 1}, %{tool: "unknown", result: "error"}}
  end

  test "the reporter has them, under these Prometheus names" do
    names = Wx.Metrics.metrics() |> Enum.map(& &1.name)

    for name <- [[:wx, :emails, :count], [:wx, :accounts, :total], [:wx, :accounts, :created, :count], [:wx, :conflicts, :count], [:wx, :push, :count], [:wx, :mcp, :calls, :count]],
        do: assert(name in names)

    reporter = :"wx_prometheus_test_#{System.unique_integer([:positive])}"
    start_supervised!({TelemetryMetricsPrometheus.Core, name: reporter, metrics: Wx.Metrics.metrics(), start_async: false})

    :telemetry.execute([:wx, :email, :sent], %{count: 1}, %{kind: "sign_in", result: "ok"})
    :telemetry.execute([:wx, :accounts], %{total: 3}, %{kind: "person"})
    :telemetry.execute([:wx, :accounts, :created], %{count: 1}, %{kind: "person"})
    :telemetry.execute([:wx, :api, :conflict], %{count: 1}, %{resource: "task"})
    :telemetry.execute([:wx, :push, :sent], %{count: 1}, %{result: "gone"})
    :telemetry.execute([:wx, :mcp, :call], %{count: 1}, %{tool: "lists", result: "ok"})

    text = TelemetryMetricsPrometheus.Core.scrape(reporter)

    for line <- [
          ~s(wx_emails_count{kind="sign_in",result="ok"} 1),
          ~s(wx_accounts_total{kind="person"} 3),
          ~s(wx_accounts_created_count{kind="person"} 1),
          ~s(wx_conflicts_count{resource="task"} 1),
          ~s(wx_push_count{result="gone"} 1),
          ~s(wx_mcp_calls_count{result="ok",tool="lists"} 1)
        ],
        do: assert(text =~ line, "#{line} not in\n#{text}")

    if System.get_env("WX_PRINT_METRICS"), do: IO.puts(text)
  end
end
