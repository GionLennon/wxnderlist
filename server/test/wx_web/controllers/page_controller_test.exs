defmodule WxWeb.PageControllerTest do
  use WxWeb.ConnCase

  test "GET / sends signed-out visitors to sign in", %{conn: conn} do
    assert redirected_to(get(conn, ~p"/")) == "/sign_in"
  end
end
