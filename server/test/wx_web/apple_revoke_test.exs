defmodule WxWeb.AppleRevokeTest do
  @moduledoc """
  Deleting an account revokes its Apple sign-in (Wx.AppleTokens, App Review guideline 5.1.1(v)):
  the code a sign-in sends is traded for a refresh token, and account deletion revokes it. A fake
  Apple (Req.Test) answers and records what it was sent.
  """
  # Not async: it swaps the Apple keys and settings in the app env.
  use WxWeb.ConnCase, async: false
  use Oban.Testing, repo: Wx.Repo

  alias Wx.{AppleTokens, Repo, User}

  setup do
    private = :public_key.generate_key({:rsa, 2048, 65537})
    {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = private
    b64 = &Base.url_encode64(:binary.encode_unsigned(&1), padding: false)
    Application.put_env(:wxnderlist, :apple_keys, [%{"kty" => "RSA", "kid" => "test-kid", "alg" => "RS256", "n" => b64.(n), "e" => b64.(e)}])

    # Our Sign in with Apple key (P-256), as the developer site gives it.
    ec = :public_key.generate_key({:namedCurve, :secp256r1})
    pem = :public_key.pem_encode([:public_key.pem_entry_encode(:ECPrivateKey, ec)])
    {:ECPrivateKey, _, _, _, public, _} = ec
    Application.put_env(:wxnderlist, :apple_sign_in, key: pem, key_id: "KEY1", team_id: "TEAM1", req_options: [plug: {Req.Test, __MODULE__}])

    test = self()

    Req.Test.stub(__MODULE__, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      form = URI.decode_query(body)
      send(test, {:apple, conn.request_path, form})

      case {conn.request_path, form["code"]} do
        {"/auth/token", "used"} -> Req.Test.json(Plug.Conn.put_status(conn, 400), %{error: "invalid_grant"})
        {"/auth/token", code} -> Req.Test.json(conn, %{access_token: "a", refresh_token: "refresh-for-" <> code, id_token: "x"})
        {"/auth/revoke", _} -> Plug.Conn.send_resp(conn, 200, "")
      end
    end)

    on_exit(fn ->
      Application.delete_env(:wxnderlist, :apple_keys)
      Application.delete_env(:wxnderlist, :apple_sign_in)
    end)

    %{private: private, public: public}
  end

  defp token(private, sub, aud \\ "app.wxlist") do
    claims = %{"iss" => "https://appleid.apple.com", "aud" => aud, "exp" => System.system_time(:second) + 600, "sub" => sub,
               "email" => "#{sub}@example.com", "email_verified" => "true"}
    enc = &Base.url_encode64(Jason.encode!(&1), padding: false)
    input = enc.(%{"alg" => "RS256", "kid" => "test-kid"}) <> "." <> enc.(claims)
    input <> "." <> Base.url_encode64(:public_key.sign(input, :sha256, private), padding: false)
  end

  defp sign_in(conn, private, sub, code) do
    params = %{"identity_token" => token(private, sub), "name" => "Pat", "device" => "iPhone"}
    params = if code, do: Map.put(params, "authorization_code", code), else: params
    %{"user_id" => id} = conn |> post("/api/sign_in/apple", params) |> json_response(200)
    Repo.get!(User, id)
  end

  defp run_jobs do
    for job <- all_enqueued(worker: AppleTokens.Exchange) ++ all_enqueued(worker: AppleTokens.Revoke) do
      result = perform_job(String.to_existing_atom("Elixir." <> job.worker), job.args)
      Repo.delete!(job)
      result
    end
  end

  test "a sign-in's code becomes a refresh token, kept encrypted; deleting the account revokes it at Apple", %{conn: conn, private: private, public: public} do
    user = sign_in(conn, private, "001.pat", "code-1")
    assert [:ok] = run_jobs()

    assert_received {:apple, "/auth/token", form}
    assert %{"client_id" => "app.wxlist", "code" => "code-1", "grant_type" => "authorization_code"} = form
    refute Map.has_key?(form, "redirect_uri")
    # The client secret is a JWT from our key, for this client.
    assert {:ok, %{"iss" => "TEAM1", "sub" => "app.wxlist", "aud" => "https://appleid.apple.com", "exp" => exp, "iat" => iat}} =
             Wx.Push.JWT.verify(form["client_secret"], public)
    assert exp - iat == 300

    user = Repo.reload!(user)
    assert user.apple_client_id == "app.wxlist"
    refute user.apple_refresh_token =~ "refresh-for"
    assert {:ok, "refresh-for-code-1"} = Wx.Secrets.decrypt(user.apple_refresh_token, "apple refresh token")

    :ok = Wx.Accounts.delete_account(user)
    # Gone from the account at once.
    assert %{apple_refresh_token: nil, apple_client_id: nil} = Repo.reload!(user)
    assert [:ok] = run_jobs()
    assert_received {:apple, "/auth/revoke", revoke}
    assert %{"client_id" => "app.wxlist", "token" => "refresh-for-code-1", "token_type_hint" => "refresh_token"} = revoke
    assert {:ok, %{"sub" => "app.wxlist"}} = Wx.Push.JWT.verify(revoke["client_secret"], public)
  end

  test "deleted before Apple answered: the token is revoked as soon as it comes", %{conn: conn, private: private} do
    user = sign_in(conn, private, "001.quick", "code-2")
    :ok = Wx.Accounts.delete_account(user)
    assert [:ok] = run_jobs()
    assert [:ok] = run_jobs()
    assert_received {:apple, "/auth/token", _}
    assert_received {:apple, "/auth/revoke", %{"token" => "refresh-for-code-2"}}
    assert %{apple_refresh_token: nil} = Repo.reload!(user)
  end

  test "no code (an older app), a used code, or no key here: nothing kept, nothing revoked, deletion works", %{conn: conn, private: private} do
    old = sign_in(conn, private, "001.old", nil)
    assert all_enqueued(worker: AppleTokens.Exchange) == []

    used = sign_in(conn, private, "001.used", "used")
    assert [{:cancel, {:apple, "invalid_grant"}}] = run_jobs()
    assert %{apple_refresh_token: nil} = Repo.reload!(used)

    Application.delete_env(:wxnderlist, :apple_sign_in)
    off = sign_in(conn, private, "001.off", "code-3")
    assert all_enqueued(worker: AppleTokens.Exchange) == []

    for u <- [old, used, off], do: :ok = Wx.Accounts.delete_account(u)
    assert run_jobs() == []
    refute_received {:apple, "/auth/revoke", _}
  end
end
