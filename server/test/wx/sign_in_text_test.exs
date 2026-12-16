defmodule Wx.SignInTextTest do
  use WxWeb.ConnCase, async: true

  test "the web's sign-in page has the apps' words and the app's colours", %{conn: conn} do
    html = conn |> get("/sign_in") |> html_response(200)
    assert html =~ Wx.SignInText.text("email_button")
    assert html =~ "Free, and run by volunteers."
    assert html =~ Wx.SignInText.text("new_here")
    # The Classic theme's variables, for the page's own element.
    assert html =~ ~s(<main class="wx-signin wx-signin-themed" id="wx-signin">)
    assert html =~ "#wx-signin { --bg-base:"

    html = conn |> recycle() |> post("/sign_in", %{"email" => "words@example.com"}) |> html_response(200)
    assert html =~ ~s(<button type="submit">#{Wx.SignInText.text("code_button")}</button>)
  end
end
