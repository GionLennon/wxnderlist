defmodule WxWeb.HealthTest do
  # Not async: one test sets an environment variable, which every test can see.
  use WxWeb.ConnCase, async: false
  import Phoenix.LiveViewTest

  test "GET /_health answers OK", %{conn: conn} do
    conn = get(conn, "/_health")
    assert response(conn, 200) == "OK"
    assert response_content_type(conn, :text)
  end

  test "each answer is measured, by who asked: Fly's check (direct) or anyone else (through its proxy)", %{conn: conn} do
    test = self()
    :telemetry.attach("health-test", [:wx, :health], fn _, measured, meta, _ -> send(test, {:health, measured, meta}) end, nil)
    on_exit(fn -> :telemetry.detach("health-test") end)

    get(conn, "/_health")
    assert_received {:health, %{duration: took}, %{from: "direct", status: 200}} when took > 0
    conn |> put_req_header("fly-client-ip", "192.0.2.1") |> get("/_health")
    assert_received {:health, _, %{from: "proxy", status: 200}}
  end

  test "a deployed server also says which commit it runs, in /_health and Settings", %{conn: conn} do
    System.put_env("WX_GIT_SHA", "585ce43abcdef")
    on_exit(fn -> System.delete_env("WX_GIT_SHA") end)

    assert response(get(conn, "/_health"), 200) == "OK 585ce43"

    # Built with changes that weren't committed: it isn't that commit.
    System.put_env("WX_GIT_SHA", "585ce43a-dirty")
    assert response(get(conn, "/_health"), 200) == "OK 585ce43-dirty"
    System.put_env("WX_GIT_SHA", "585ce43abcdef")

    user = Wx.SyncHelpers.user!("ann")
    token = Wx.Accounts.issue_token(user, "Web")
    signed_in = conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, token)
    {:ok, _view, html} = live(signed_in, "/app/settings")
    assert html =~ "Server version 585ce43"
  end
end
