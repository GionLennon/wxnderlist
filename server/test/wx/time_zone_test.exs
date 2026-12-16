defmodule Wx.TimeZoneTest do
  @moduledoc """
  A person's "today" is reckoned in their synced `time_zone` setting (UTC
  until one is known): MCP's due_today/overdue and today counts, quick add
  ("tomorrow") and an undated repeating to-do's next date.
  """
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.{Repo, Web}

  defp set_zone(user, zone) do
    case Repo.get_by(Wx.Setting, user_id: user.id, key: "time_zone") do
      nil -> Wx.Api.Router.call("POST", "settings", %{"id" => Web.new_id(), "key" => "time_zone", "value" => zone}, user)
      s -> Wx.Api.Router.call("PUT", "settings/#{s.id}", %{"revision" => s.revision, "value" => zone}, user)
    end
  end

  defp tool(conn, token, name, args) do
    body =
      conn
      |> put_req_header("authorization", "Bearer #{token}")
      |> put_req_header("content-type", "application/json")
      |> post("/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: "tools/call", params: %{name: name, arguments: args}}))
      |> json_response(200)

    %{"result" => %{"content" => [%{"text" => text}], "isError" => false}} = body
    Jason.decode!(text)
  end

  # A zone whose date differs from UTC's right now: UTC+14 once it's 10:00 UTC,
  # UTC-12 before noon UTC (one of them always does).
  defp zone_off_utc_today(now) do
    if now.hour >= 10, do: {"Pacific/Kiritimati", Date.add(DateTime.to_date(now), 1)}, else: {"Etc/GMT+12", Date.add(DateTime.to_date(now), -1)}
  end

  setup do
    ann = user!("ann")
    %{ann: ann, token: Wx.Accounts.issue_token(ann, "agent")}
  end

  test "the day near midnight in New York, UTC until a zone is known", %{ann: ann} do
    before_midnight = ~U[2026-12-06 04:30:00Z]
    after_midnight = ~U[2026-12-06 05:30:00Z]

    assert Wx.MCP.day(ann, before_midnight) == {~D[2026-12-06], "UTC"}

    {:ok, _} = set_zone(ann, "America/New_York")
    assert Wx.MCP.day(ann, before_midnight) == {~D[2026-12-05], "America/New_York"}
    assert Wx.MCP.day(ann, after_midnight) == {~D[2026-12-06], "America/New_York"}
    # Summer time: midnight is 04:00 UTC.
    assert Wx.MCP.day(ann, ~U[2026-07-01 03:59:00Z]) == {~D[2026-06-30], "America/New_York"}
    assert Wx.MCP.day(ann, ~U[2026-07-01 04:00:00Z]) == {~D[2026-07-01], "America/New_York"}
    assert Web.utc_offset("America/New_York", before_midnight) == -5 * 3600

    # Ahead of UTC: Tokyo's tomorrow starts at 15:00 UTC.
    {:ok, _} = set_zone(ann, "Asia/Tokyo")
    assert Wx.MCP.day(ann, ~U[2026-12-05 15:00:00Z]) == {~D[2026-12-06], "Asia/Tokyo"}

    # A zone the database doesn't know (the setting only checks its shape) is UTC.
    {:ok, _} = set_zone(ann, "Mars/Olympus_Mons")
    assert Wx.MCP.day(ann, before_midnight) == {~D[2026-12-06], "UTC"}
    assert {:error, 422, _} = set_zone(ann, "not a zone")
  end

  test "MCP's due_today, overdue and today count follow the person's zone", %{conn: conn, ann: ann, token: token} do
    now = DateTime.utc_now()
    {zone, local_today} = zone_off_utc_today(now)
    utc_today = DateTime.to_date(now)
    {:ok, _} = set_zone(ann, zone)

    list = list!(ann, "Bills")
    task!(ann, list, "Local today", %{"due_date" => Date.to_iso8601(local_today)})
    task!(ann, list, "UTC today", %{"due_date" => Date.to_iso8601(utc_today)})

    tasks = tool(conn, token, "tasks", %{list: "Bills"})
    flags = Map.new(tasks, &{&1["title"], {&1["due_today"], &1["overdue"]}})
    # UTC's today is the person's tomorrow (ahead) or yesterday (behind).
    utc_flags = if Date.compare(utc_today, local_today) == :lt, do: {false, true}, else: {false, false}
    assert flags == %{"Local today" => {true, false}, "UTC today" => utc_flags}
    assert Enum.all?(tasks, &(&1["time_zone"] == zone))

    %{"smart_lists" => smart} = tool(conn, token, "lists", %{})
    today_count = Enum.find(smart, &(&1["name"] == "today"))["count"]
    # Today holds what's due today or overdue, in the person's day.
    assert today_count == if(utc_flags == {false, true}, do: 2, else: 1)
  end

  test "MCP add_task reads \"tomorrow\" in the person's zone", %{conn: conn, ann: ann, token: token} do
    {zone, local_today} = zone_off_utc_today(DateTime.utc_now())
    {:ok, _} = set_zone(ann, zone)
    %{"added" => added} = tool(conn, token, "add_task", %{list: "Inbox", title: "call mum tomorrow"})
    assert added["due_date"] == Date.to_iso8601(Date.add(local_today, 1))
  end

  test "an undated repeating to-do's next one is due from the completer's today", %{ann: ann} do
    {zone, local_today} = zone_off_utc_today(DateTime.utc_now())
    {:ok, _} = set_zone(ann, zone)
    t = task!(ann, inbox!(ann), "Water plants", %{"recurrence_type" => "day", "recurrence_interval" => 1})
    {:ok, _} = Wx.Api.Router.call("PUT", "tasks/#{t.id}", %{"revision" => reload(t).revision, "completed" => true}, ann)
    next = Repo.get!(Wx.Task, reload(t).next_occurrence_id)
    assert next.due_date == Date.add(local_today, 1)
  end

  test "the web saves the browser's zone only when it differs", %{ann: ann} do
    zone = fn -> Repo.get_by(Wx.Setting, user_id: ann.id, key: "time_zone") end

    WxWeb.AppLive.save_time_zone(ann, "America/New_York")
    first = zone.()
    assert first.value == "America/New_York"

    # The same zone again: no write, no new revision.
    WxWeb.AppLive.save_time_zone(ann, "America/New_York")
    assert zone.().revision == first.revision

    # Unknown, empty or missing zones are left alone.
    for z <- ["Mars/Olympus_Mons", "", nil], do: WxWeb.AppLive.save_time_zone(ann, z)
    assert zone.().value == "America/New_York"

    WxWeb.AppLive.save_time_zone(ann, "Europe/Berlin")
    assert %{value: "Europe/Berlin"} = zone.()
    assert Web.time_zone(ann) == "Europe/Berlin"
  end

  test "the web app's connect params carry the zone", %{conn: conn, ann: ann} do
    conn = conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(ann, "Web"))
    {:ok, _view, _html} = conn |> put_connect_params(%{"tz_offset" => -300, "time_zone" => "America/New_York"}) |> live("/app")
    assert Web.time_zone(ann) == "America/New_York"
  end
end
