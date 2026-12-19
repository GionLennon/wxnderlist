defmodule WxWeb.AppleWebSignInTest do
  # Not async: it swaps the Apple keys and the Services ID in the app env.
  use WxWeb.ConnCase, async: false

  @services_id "com.example.wxnderlist.signin"

  setup do
    private = :public_key.generate_key({:rsa, 2048, 65537})
    {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = private
    jwk = %{"kty" => "RSA", "kid" => "test-kid", "alg" => "RS256", "use" => "sig",
            "n" => Base.url_encode64(:binary.encode_unsigned(n), padding: false),
            "e" => Base.url_encode64(:binary.encode_unsigned(e), padding: false)}
    Application.put_env(:wxnderlist, :apple_keys, [jwk])
    Application.put_env(:wxnderlist, :apple_services_id, @services_id)

    on_exit(fn ->
      Application.delete_env(:wxnderlist, :apple_keys)
      Application.delete_env(:wxnderlist, :apple_services_id)
    end)

    %{private: private}
  end

  defp token(private, claims) do
    enc = &Base.url_encode64(Jason.encode!(&1), padding: false)
    input = enc.(%{"alg" => "RS256", "kid" => "test-kid"}) <> "." <> enc.(claims)
    input <> "." <> Base.url_encode64(:public_key.sign(input, :sha256, private), padding: false)
  end

  defp claims(nonce, extra \\ %{}) do
    Map.merge(%{"iss" => "https://appleid.apple.com", "aud" => @services_id, "exp" => System.system_time(:second) + 600,
                "sub" => "001234.web", "email" => "pat@example.com", "email_verified" => "true", "nonce" => nonce}, extra)
  end

  defp hash(v), do: Base.url_encode64(:crypto.hash(:sha256, v), padding: false)

  # Follows the redirect to Apple: its state and nonce.
  defp to_apple(conn) do
    location = redirected_to(conn, 302)
    assert "https://appleid.apple.com/auth/authorize?" <> query = location
    params = URI.decode_query(query)
    assert params["client_id"] == @services_id
    assert params["redirect_uri"] == WxWeb.Endpoint.url() <> "/auth/apple/callback"
    assert params["response_mode"] == "form_post"
    {params["state"], params["nonce"]}
  end

  test "Apple returns to the name the sign-in began on, if it's one of the server's", %{conn: conn} do
    Application.put_env(:wxnderlist, :hosts, ["app.wxnderlist.app", "app.wxlist.app"])
    on_exit(fn -> Application.delete_env(:wxnderlist, :hosts) end)
    return = fn host ->
      conn = get(%{conn | host: host}, "/auth/apple", %{"challenge" => hash("a-secret-only-the-app-knows-0123456789abcdefghij")})
      "https://appleid.apple.com/auth/authorize?" <> query = redirected_to(conn, 302)
      URI.parse(URI.decode_query(query)["redirect_uri"])
    end
    assert %URI{host: "app.wxlist.app", path: "/auth/apple/callback"} = return.("app.wxlist.app")
    assert return.("elsewhere.example") == URI.parse(WxWeb.Endpoint.url() <> "/auth/apple/callback")
  end

  test "the web app on a name Apple can't return to goes to the server's own name first, once", %{conn: conn} do
    Application.put_env(:wxnderlist, :hosts, ["app.wxnderlist.app", "app.wxlist.app"])
    on_exit(fn -> Application.delete_env(:wxnderlist, :hosts) end)

    moved = get(%{conn | host: "elsewhere.example"}, "/auth/apple")
    assert redirected_to(moved, 302) == WxWeb.Endpoint.url() <> "/auth/apple?moved=1"
    # The secret is made where the sign-in finishes, not here.
    refute get_session(moved, :apple_verifier)

    for {host, path} <- [{"app.wxnderlist.app", "/auth/apple?moved=1"}, {"app.wxlist.app", "/auth/apple"}, {"elsewhere.example", "/auth/apple?moved=1"}] do
      conn = get(%{build_conn() | host: host}, path)
      assert "https://appleid.apple.com/" <> _ = redirected_to(conn, 302)
      assert get_session(conn, :apple_verifier)
    end
  end

  defp app_reply(conn) do
    assert "wxnderlist://apple-sign-in?" <> query = redirected_to(conn, 302)
    URI.decode_query(query)
  end

  test "the Mac app: Apple's page, then a one-time code that works only with the app's secret", %{conn: conn, private: private} do
    verifier = "a-secret-only-the-app-knows-0123456789abcdefghij"
    {state, nonce} = to_apple(get(conn, "/auth/apple", %{"challenge" => hash(verifier), "device" => "Pat's Mac"}))

    user = Jason.encode!(%{"name" => %{"firstName" => "Pat", "lastName" => "Lee"}, "email" => "pat@example.com"})
    conn = post(build_conn(), "/auth/apple/callback", %{"state" => state, "id_token" => token(private, claims(nonce)), "code" => "x", "user" => user})
    %{"code" => code} = app_reply(conn)

    device_id = Wx.UUIDv7.generate()

    # Without the secret, the code is useless.
    assert %{"error" => "invalid_code"} = json_response(post(build_conn(), "/api/sign_in/apple/web", %{"code" => code, "verifier" => "someone-else"}), 401)

    assert %{"token" => t, "user_id" => id, "email" => "pat@example.com", "new_user" => true, "new_account" => false, "name" => "Pat Lee"} =
             json_response(post(build_conn(), "/api/sign_in/apple/web", %{"code" => code, "verifier" => verifier, "device_id" => device_id}), 200)

    assert Wx.Repo.get_by!(Wx.ApiToken, token_hash: Wx.Accounts.hash_token(t)).device_id == device_id

    user = Wx.Accounts.user_for_token(t)
    assert user.id == id and user.name == "Pat Lee" and user.apple_sub == "001234.web"
  end

  test "the web app: Apple's page, then signed in to this browser", %{conn: conn, private: private} do
    conn = get(conn, "/sign_in")
    assert html_response(conn, 200) =~ "Sign in with Apple"

    conn = get(recycle(conn), "/auth/apple")
    {state, nonce} = to_apple(conn)

    callback = post(build_conn(), "/auth/apple/callback", %{"state" => state, "id_token" => token(private, claims(nonce))})
    assert "/auth/apple/finish?" <> _ = finish = redirected_to(callback, 302)

    conn = get(recycle(conn), finish)
    # A new account Apple gave no name for: asked once, prefilled with the guess.
    assert redirected_to(conn, 302) == "/welcome"
    assert Wx.Accounts.user_for_token(get_session(conn, :token)).email == "pat@example.com"
    assert html_response(get(recycle(conn), "/welcome"), 200) =~ ~s(value="Pat")
  end

  test "the web app: a code from another browser doesn't sign this one in", %{conn: conn, private: private} do
    {state, nonce} = to_apple(get(conn, "/auth/apple"))
    callback = post(build_conn(), "/auth/apple/callback", %{"state" => state, "id_token" => token(private, claims(nonce))})

    other = get(build_conn(), redirected_to(callback, 302))
    assert html_response(other, 200) =~ "didn&#39;t work"
    refute get_session(other, :token)
  end

  test "refused: a token with another nonce, a forged state, a cancelled sign-in", %{conn: conn, private: private} do
    {state, _nonce} = to_apple(get(conn, "/auth/apple", %{"challenge" => hash(String.duplicate("v", 43))}))

    conn = post(build_conn(), "/auth/apple/callback", %{"state" => state, "id_token" => token(private, claims("someone-elses-nonce"))})
    assert app_reply(conn) == %{"error" => "invalid"}

    conn = post(build_conn(), "/auth/apple/callback", %{"state" => "forged", "id_token" => token(private, claims("n"))})
    assert app_reply(conn) == %{"error" => "expired"}

    conn = post(build_conn(), "/auth/apple/callback", %{"state" => state, "error" => "user_cancelled_authorize"})
    assert app_reply(conn) == %{"error" => "cancelled"}

    assert Wx.Repo.aggregate(Wx.User, :count) == 0
  end

  test "off without a Services ID: no button, no route, and the apps are told", %{conn: conn} do
    assert %{"apple_web" => true} = json_response(get(conn, "/api/sign_in/options"), 200)
    Application.delete_env(:wxnderlist, :apple_services_id)

    assert %{"apple_web" => false} = json_response(get(build_conn(), "/api/sign_in/options"), 200)
    assert response(get(build_conn(), "/auth/apple"), 404)
    refute html_response(get(build_conn(), "/sign_in"), 200) =~ "/auth/apple"
  end
end
