defmodule Wx.SmartDaysTest do
  @moduledoc """
  Today and Tomorrow, the smart lists of days, on the person's day in their
  zone: the cases in fixtures/smart_days.json (WxCore passes the same ones),
  a repeating to-do whose next date is tomorrow, MCP's Tomorrow, and when
  Tomorrow shows (auto by default).
  """
  use WxWeb.ConnCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Repo, Web}

  @fixture Path.expand("../../../fixtures/smart_days.json", __DIR__) |> File.read!() |> Jason.decode!()

  defp set_zone(user, zone) do
    case Repo.get_by(Wx.Setting, user_id: user.id, key: "time_zone") do
      nil -> Wx.Api.Router.call("POST", "settings", %{"id" => Web.new_id(), "key" => "time_zone", "value" => zone}, user)
      s -> Wx.Api.Router.call("PUT", "settings/#{s.id}", %{"revision" => s.revision, "value" => zone}, user)
    end
  end

  defp setting!(user, key, value), do: {:ok, _} = Wx.Api.Router.call("POST", "settings", %{"id" => Web.new_id(), "key" => key, "value" => value}, user)

  defp complete!(user, task, done \\ true),
    do: {:ok, _} = Wx.Api.Router.call("PUT", "tasks/#{task.id}", %{"revision" => reload(task).revision, "completed" => done}, user)

  defp titles(user, kind, today), do: user |> Web.tasks({:smart, kind}, today) |> Enum.map(& &1.title) |> Enum.sort()
  defp shown(user, today), do: user |> Web.visible_smart_lists(today) |> Enum.map(&elem(&1, 0))

  test "the fixture's cases: the person's day in their zone, and what Today and Tomorrow hold" do
    assert length(@fixture["cases"]) >= 7

    for {c, i} <- Enum.with_index(@fixture["cases"]) do
      user = user!("p#{i}")
      {:ok, _} = set_zone(user, c["time_zone"])
      {:ok, now, 0} = DateTime.from_iso8601(c["now"])
      {today, _zone} = Web.today(user, now)
      assert Date.to_iso8601(today) == c["today"], c["name"]
      assert Date.to_iso8601(Date.add(today, 1)) == c["tomorrow"], c["name"]

      list = list!(user, "Days")

      for {t, j} <- Enum.with_index(c["todos"]) do
        task = task!(user, list, "t#{j}", %{"due_date" => t["due_date"]})
        if t["completed"], do: complete!(user, task)
      end

      expected = fn kind -> for({t, j} <- Enum.with_index(c["todos"]), t["in"] == kind, do: "t#{j}") |> Enum.sort() end
      assert titles(user, "today", today) == expected.("today"), c["name"]
      assert titles(user, "tomorrow", today) == expected.("tomorrow"), c["name"]
    end
  end

  test "Tomorrow comes right after Today, auto by default: it shows only while something open is due tomorrow" do
    ann = user!("ann")
    list = list!(ann, "Home")
    today = ~D[2026-12-06]
    task!(ann, list, "Today's", %{"due_date" => "2026-12-06"})
    assert shown(ann, today) == ~w(today)

    soon = task!(ann, list, "Tomorrow's", %{"due_date" => "2026-12-07"})
    assert shown(ann, today) == ~w(today tomorrow)
    assert {"tomorrow", 1} in Web.visible_smart_lists(ann, today)

    # Completed: gone. Back, then moved to the day after: gone.
    complete!(ann, soon)
    assert shown(ann, today) == ~w(today)
    complete!(ann, soon, false)
    assert shown(ann, today) == ~w(today tomorrow)
    {:ok, _} = Wx.Api.Router.call("PUT", "tasks/#{soon.id}", %{"revision" => reload(soon).revision, "due_date" => "2026-12-08"}, ann)
    assert shown(ann, today) == ~w(today)

    # After midnight the 7th's to-dos are Today's (overdue ones never go in Tomorrow).
    {:ok, _} = Wx.Api.Router.call("PUT", "tasks/#{soon.id}", %{"revision" => reload(soon).revision, "due_date" => "2026-12-07"}, ann)
    assert titles(ann, "today", ~D[2026-12-07]) == ["Today's", "Tomorrow's"]
    assert shown(ann, ~D[2026-12-07]) == ~w(today)

    # Show and hide follow the setting.
    setting!(ann, "smart_list.tomorrow", "show")
    assert shown(ann, ~D[2026-12-07]) == ~w(today tomorrow)
    refute match?({:ok, _}, Wx.Api.Router.call("POST", "settings", %{"id" => Web.new_id(), "key" => "smart_list.tomorrow", "value" => "true"}, ann))
  end

  test "a repeating to-do due today, completed: the next one is due tomorrow, in Tomorrow" do
    ann = user!("ann")
    {today, _} = Web.today(ann)
    t = task!(ann, inbox!(ann), "Water plants", %{"due_date" => Date.to_iso8601(today), "recurrence_type" => "day", "recurrence_interval" => 1})
    assert titles(ann, "tomorrow", today) == []
    complete!(ann, t)
    assert titles(ann, "today", today) == []
    assert titles(ann, "tomorrow", today) == ["Water plants"]
    assert "tomorrow" in shown(ann, today)
  end

  test "MCP lists Tomorrow after Today with its count, and tasks reads it, in the person's zone", %{conn: conn} do
    ann = user!("ann")
    token = Wx.Accounts.issue_token(ann, "agent")
    # A zone whose date differs from UTC's right now (UTC+14 from 10:00 UTC, UTC-12 before).
    now = DateTime.utc_now()
    {zone, local_today} = if now.hour >= 10, do: {"Pacific/Kiritimati", Date.add(DateTime.to_date(now), 1)}, else: {"Etc/GMT+12", Date.add(DateTime.to_date(now), -1)}
    {:ok, _} = set_zone(ann, zone)
    list = list!(ann, "Bills")
    task!(ann, list, "Local tomorrow", %{"due_date" => Date.to_iso8601(Date.add(local_today, 1))})
    task!(ann, list, "UTC tomorrow", %{"due_date" => Date.to_iso8601(Date.add(DateTime.to_date(now), 1))})

    tool = fn name, args ->
      conn
      |> put_req_header("authorization", "Bearer #{token}")
      |> put_req_header("content-type", "application/json")
      |> post("/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: "tools/call", params: %{name: name, arguments: args}}))
      |> json_response(200)
      |> then(fn %{"result" => %{"content" => [%{"text" => text}], "isError" => false}} -> Jason.decode!(text) end)
    end

    %{"smart_lists" => smart} = tool.("lists", %{})
    assert Enum.map(smart, & &1["name"]) == ~w(today tomorrow starred assigned)
    assert Enum.find(smart, &(&1["name"] == "tomorrow"))["count"] == 1
    assert Enum.map(tool.("tasks", %{list: "tomorrow"}), & &1["title"]) == ["Local tomorrow"]
  end
end
