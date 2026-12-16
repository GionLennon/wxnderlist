defmodule WxWeb.BrowserTest do
  use ExUnit.Case, async: true
  alias WxWeb.Browser

  test "a browser and what it runs on, from our own list of names" do
    for {agent, name} <- [
          {"Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1", "Safari on iPhone"},
          {"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15", "Safari on Mac"},
          {"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36", "Chrome on Mac"},
          {"Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/148.0 Mobile/15E148 Safari/604.1", "Chrome on iPhone"},
          {"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36 Edg/148.0.0.0", "Edge on Windows"},
          {"Mozilla/5.0 (X11; Linux x86_64; rv:150.0) Gecko/20100101 Firefox/150.0", "Firefox on Linux"},
          {"Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Mobile Safari/537.36", "Chrome on Android"},
          {"curl/8.14.1", "Web"},
          {"<script>alert(1)</script>", "Web"},
          {nil, "Web"}
        ],
        do: assert(Browser.name(agent) == name)
  end

  test "the security log says it in words" do
    say = fn device -> Wx.Security.describe(%Wx.Security.Event{kind: "signed_in", detail: %{"device" => device, "method" => "email"}}) end
    assert say.("Safari on iPhone") == "Signed in with Safari on iPhone"
    assert say.("Pat's iPhone") == "Signed in on Pat's iPhone"
    assert say.("Web") == "Signed in on Web"
    assert Wx.Security.describe(%Wx.Security.Event{kind: "signed_out", detail: %{"device" => "Safari on iPhone"}}) == "Signed out in Safari on iPhone"
  end
end
