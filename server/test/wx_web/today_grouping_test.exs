defmodule WxWeb.TodayGroupingTest do
  @moduledoc "Today groups by date while something in it is overdue (Wx.Grouping.standard/2, fixtures/grouping.json), so Overdue is first."
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.Api.Router

  setup %{conn: conn} do
    ann = user!("ann")
    token = Wx.Accounts.issue_token(ann, "Web")
    conn = conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, token)
    %{ann: ann, conn: conn, list: list!(ann, "Errands")}
  end

  defp add(ann, list, title, due) do
    {:ok, %{object: t}} = Router.call("POST", "tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => title, "due_date" => Date.to_iso8601(due)}, ann)
    t
  end

  test "nothing overdue: Today has no headings; something overdue: by date, Overdue first; a pick still wins", %{conn: conn, ann: ann, list: list} do
    today = Date.utc_today()
    add(ann, list, "Milk", today)
    {:ok, view, _} = live(conn, "/app/smart/today")
    refute has_element?(view, "section[data-section]")

    late = add(ann, list, "Pay the rent", Date.add(today, -3))
    {:ok, view, _} = live(conn, "/app/smart/today")
    assert ["date:overdue" | _] = Regex.scan(~r/data-section="([^"]+)"/, render(view), capture: :all_but_first) |> List.flatten()
    assert has_element?(view, "section[data-section='date:overdue'] li[data-id='#{late.id}']")

    render_click(view, "group", %{"by" => "none"})
    refute has_element?(view, "section[data-section]")
  end
end
