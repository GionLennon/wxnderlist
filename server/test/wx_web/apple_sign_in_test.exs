defmodule WxWeb.AppleSignInTest do
  # Not async: it swaps the Apple keys in the app env.
  use WxWeb.ConnCase, async: false

  import Wx.SyncHelpers

  # A key pair standing in for Apple's.
  setup do
    private = :public_key.generate_key({:rsa, 2048, 65537})
    {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = private

    jwk = %{
      "kty" => "RSA",
      "kid" => "test-kid",
      "alg" => "RS256",
      "use" => "sig",
      "n" => Base.url_encode64(:binary.encode_unsigned(n), padding: false),
      "e" => Base.url_encode64(:binary.encode_unsigned(e), padding: false)
    }

    Application.put_env(:wxnderlist, :apple_keys, [jwk])
    on_exit(fn -> Application.delete_env(:wxnderlist, :apple_keys) end)
    %{private: private}
  end

  defp token(private, claims, kid \\ "test-kid") do
    enc = &Base.url_encode64(Jason.encode!(&1), padding: false)
    input = enc.(%{"alg" => "RS256", "kid" => kid}) <> "." <> enc.(claims)
    input <> "." <> Base.url_encode64(:public_key.sign(input, :sha256, private), padding: false)
  end

  defp claims(extra) do
    Map.merge(
      %{
        "iss" => "https://appleid.apple.com",
        "aud" => "app.wxlist",
        "exp" => System.system_time(:second) + 600,
        "sub" => "001234.abcdef",
        "email" => "Pat@Example.com",
        "email_verified" => "true"
      },
      extra
    )
  end

  test "a new Apple user gets an account (with the welcome list); the next sign-in finds it by Apple id",
       %{conn: conn, private: private} do
    conn =
      post(conn, "/api/sign_in/apple", %{
        "identity_token" => token(private, claims(%{})),
        "name" => "Pat",
        "device" => "iPhone"
      })

    # Apple gave a name: nothing to ask.
    assert %{"token" => t, "new_user" => true, "new_account" => false, "name" => "Pat", "user_id" => id} = json_response(conn, 200)
    user = Wx.Accounts.user_for_token(t)

    assert user.id == id and user.email == "pat@example.com" and user.name == "Pat" and
             user.apple_sub == "001234.abcdef"

    assert Wx.Repo.get_by(Wx.List, created_by_id: id, title: Wx.SampleList.title())

    # Later tokens may leave out the email; the Apple id is enough.
    conn =
      post(build_conn(), "/api/sign_in/apple", %{
        "identity_token" => token(private, claims(%{"email" => nil}))
      })

    assert %{"user_id" => ^id, "new_user" => false, "new_account" => false} = json_response(conn, 200)
  end

  test "a new Apple user Apple gave no name for: a guess, and new_account so the app asks", %{conn: conn, private: private} do
    conn = post(conn, "/api/sign_in/apple", %{"identity_token" => token(private, claims(%{})), "device" => "iPhone"})
    assert %{"new_user" => true, "new_account" => true, "name" => "Pat", "email" => "pat@example.com"} = json_response(conn, 200)
  end

  test "an existing email account is linked rather than duplicated", %{
    conn: conn,
    private: private
  } do
    ann = user!("ann")

    conn =
      post(conn, "/api/sign_in/apple", %{
        "identity_token" => token(private, claims(%{"email" => ann.email, "sub" => "ann-apple"}))
      })

    assert %{"user_id" => id, "new_user" => false} = json_response(conn, 200)
    assert id == ann.id
    assert Wx.Repo.get!(Wx.User, ann.id).apple_sub == "ann-apple"
  end

  test "an address Apple hasn't verified neither links an account nor makes one", %{conn: conn, private: private} do
    ann = user!("ann")

    for verified <- [false, "false", nil] do
      conn = post(conn, "/api/sign_in/apple", %{"identity_token" => token(private, claims(%{"email" => ann.email, "email_verified" => verified, "sub" => "mallory-apple"}))})
      assert json_response(conn, 422)
    end

    assert Wx.Repo.get!(Wx.User, ann.id).apple_sub == nil
    refute Wx.Repo.get_by(Wx.User, apple_sub: "mallory-apple")
  end

  test "Apple's keys: fetched in the background, hourly, a failure retried in a minute and the old keys kept; an unknown kid fetches at most once a minute" do
    Application.delete_env(:wxnderlist, :apple_keys)
    me = self()
    answers = :counters.new(1, [])

    fetch = fn ->
      :counters.add(answers, 1, 1)
      send(me, :fetched)

      if :counters.get(answers, 1) == 2,
        do: [],
        else: [%{"kid" => "k#{:counters.get(answers, 1)}"}]
    end

    name = :"apple_keys_test_#{System.unique_integer([:positive])}"
    Application.put_env(:wxnderlist, :apple_keys_fetch, true)

    on_exit(fn ->
      Application.put_env(:wxnderlist, :apple_keys_fetch, false)
      :persistent_term.erase(name)
    end)

    pid = start_supervised!({Wx.AppleKeys, name: name, fetch: fetch})

    # At start, before any sign-in.
    assert_receive :fetched
    _ = :sys.get_state(pid)
    assert [%{"kid" => "k1"}] = Wx.AppleKeys.keys(name)

    # A nudge within the minute doesn't fetch; a failed fetch keeps what was there.
    Wx.AppleKeys.nudge(name)
    refute_receive :fetched, 50
    send(pid, :fetch)
    assert_receive :fetched
    _ = :sys.get_state(pid)
    assert [%{"kid" => "k1"}] = Wx.AppleKeys.keys(name)

    assert Wx.AppleKeys.next_fetch(true) == 3600
    assert Wx.AppleKeys.next_fetch(false) == 60
    assert Wx.AppleKeys.nudge_fetches?(nil, 100)
    refute Wx.AppleKeys.nudge_fetches?(100, 159)
    assert Wx.AppleKeys.nudge_fetches?(100, 160)
  end

  test "bad tokens are refused: wrong audience, issuer, expired, unknown key, tampered, wrong signer",
       %{conn: conn, private: private} do
    other = :public_key.generate_key({:rsa, 2048, 65537})

    bad = [
      token(private, claims(%{"aud" => "com.someone.else"})),
      token(private, claims(%{"iss" => "https://evil.example.com"})),
      token(private, claims(%{"exp" => System.system_time(:second) - 1})),
      token(private, claims(%{}), "other-kid"),
      token(other, claims(%{})),
      (fn ->
         [h, _p, s] = String.split(token(private, claims(%{})), ".")

         h <>
           "." <>
           Base.url_encode64(Jason.encode!(claims(%{"sub" => "someone"})), padding: false) <>
           "." <> s
       end).(),
      "not.a.jwt"
    ]

    reasons =
      for t <- bad do
        assert %{"error" => "invalid_token", "reason" => reason, "message" => message} =
                 json_response(post(conn, "/api/sign_in/apple", %{"identity_token" => t}), 401)

        assert message =~ "(#{reason})"
        reason
      end

    # Each failure says which check it failed, so one can be told apart without the server's logs.
    assert "bad_audience" in reasons
    assert "expired" in reasons

    assert Wx.Repo.aggregate(Wx.User, :count) == 0
  end

  test "no Apple id match and no email can't make an account", %{conn: conn, private: private} do
    assert %{"error" => "no_email"} =
             json_response(
               post(conn, "/api/sign_in/apple", %{
                 "identity_token" => token(private, claims(%{"email" => nil, "sub" => "nobody"}))
               }),
               422
             )
  end

  # Every server's people use the same apps, so a server someone signs in to could try their
  # token here.
  describe "a token is only good at the server it was asked for" do
    setup do
      Application.put_env(:wxnderlist, :hosts, ["app.example.com", "other.example.com"])
      on_exit(fn -> Application.delete_env(:wxnderlist, :hosts) end)
    end

    defp for_server(private, host, secret), do: token(private, claims(%{"nonce" => Wx.AppleAuth.nonce(host, secret)}))
    defp sign_in(params), do: build_conn() |> post("/api/sign_in/apple", params)

    test "signing in: one made for any of this server's names", %{private: private} do
      for host <- ["app.example.com", "other.example.com"] do
        assert %{"token" => _} = %{"identity_token" => for_server(private, host, "s3cret"), "nonce_secret" => "s3cret"} |> sign_in() |> json_response(200)
      end
    end

    test "signing in: refused when made for another server, whatever is sent with it", %{private: private} do
      elsewhere = for_server(private, "evil.example.net", "s3cret")
      ours = for_server(private, "app.example.com", "s3cret")

      for params <- [
            %{"identity_token" => elsewhere, "nonce_secret" => "s3cret"},
            %{"identity_token" => elsewhere},
            %{"identity_token" => ours},
            %{"identity_token" => ours, "nonce_secret" => "guess"},
            %{"identity_token" => ours, "nonce_secret" => %{"a" => "map"}},
            %{"identity_token" => token(private, claims(%{"nonce" => 1})), "nonce_secret" => "s3cret"}
          ] do
        assert %{"reason" => "bad_nonce"} = params |> sign_in() |> json_response(401)
      end

      assert Wx.Accounts.get_user_by_email("pat@example.com") == nil
    end

    test "linking an Apple ID and keeping a guest's account check it too", %{private: private} do
      {:ok, %{user: guest}} = Wx.Guests.create({10, 9, 7, 1})
      elsewhere = %{"identity_token" => for_server(private, "evil.example.net", "s3cret"), "nonce_secret" => "s3cret"}
      ours = %{"identity_token" => for_server(private, "app.example.com", "s3cret"), "nonce_secret" => "s3cret"}

      for {user, path} <- [{user!("ann"), "apple_link"}, {guest, "apple"}] do
        assert {:error, 422, %{message: message}} = Wx.Api.Router.call("POST", "users/#{user.id}/#{path}", elsewhere, user)
        assert message =~ "bad_nonce"
        assert Wx.Repo.get!(Wx.User, user.id).apple_sub == nil
        assert {:ok, _} = Wx.Api.Router.call("POST", "users/#{user.id}/#{path}", ours, user)
        assert Wx.Repo.get!(Wx.User, user.id).apple_sub == "001234.abcdef"
        Wx.Repo.update_all(Wx.User, set: [apple_sub: nil])
      end
    end

    test "the nonce is the one the apps make (fixtures/apple_nonce.json)" do
      for c <- "../fixtures/apple_nonce.json" |> File.read!() |> Jason.decode!() |> Map.fetch!("cases") do
        assert Wx.AppleAuth.nonce(c["host"], c["secret"]) == c["nonce"]
      end
    end
  end

  describe "a guest keeping their account with an Apple ID" do
    defp guest! do
      {:ok, %{user: guest}} = Wx.Guests.create({10, 9, 8, rem(System.unique_integer([:positive]), 250)})
      guest
    end

    defp keep(guest, token), do: Wx.Api.Router.call("POST", "users/#{guest.id}/apple", %{"identity_token" => token}, guest)

    test "an address Apple says is verified becomes theirs", %{private: private} do
      guest = guest!()
      assert {:ok, _} = keep(guest, token(private, claims(%{})))
      assert %{email: "pat@example.com", apple_sub: "001234.abcdef"} = Wx.Repo.get!(Wx.User, guest.id)
    end

    test "one that isn't verified is refused", %{private: private} do
      for extra <- [%{"email_verified" => "false"}, %{"email_verified" => false}, %{"email_verified" => nil}] do
        guest = guest!()
        assert {:error, 422, %{message: message}} = keep(guest, token(private, claims(extra)))
        assert message =~ "Apple didn't share an email"
        assert Wx.Guests.guest?(Wx.Repo.get!(Wx.User, guest.id))
      end
    end

    test "someone's extra address is taken too", %{private: private} do
      ann = user!("ann")
      {:ok, %{link: "/account/emails/" <> token}} = Wx.UserEmails.start(ann, "pat@example.com")
      {:ok, _, _} = Wx.UserEmails.confirm(ann, token)
      guest = guest!()
      assert {:error, 422, %{message: message}} = keep(guest, token(private, claims(%{})))
      assert message =~ "already has an account"
      assert Wx.Guests.guest?(Wx.Repo.get!(Wx.User, guest.id))
    end
  end

  test "an email or code that isn't text is refused, not an error", %{conn: conn} do
    assert json_response(post(conn, "/api/sign_in", %{"email" => 5}), 422)
    assert json_response(post(conn, "/api/sign_in/verify", %{"email" => ["x"], "code" => 5}), 422)
    assert html_response(post(conn, "/sign_in", %{"email" => ["x"]}), 200) =~ "Enter your email."
    assert html_response(post(conn, "/sign_in/verify", %{"email" => %{"a" => "b"}, "code" => "1"}), 200) =~ "Enter your email."
  end

  test "after too many wrong codes the web and the apps say a link was sent", %{conn: conn} do
    email = "locked-#{System.unique_integer([:positive])}@example.com"

    for _ <- 1..4 do
      {:ok, %{code: code}} = Wx.SignIn.start(email)
      for _ <- 1..5, do: Wx.SignIn.finish(email, if(code == "000000", do: "111111", else: "000000"))
      # Earlier ones don't count toward the hour's five.
      Wx.Repo.update_all(Wx.SignIn.Request, set: [created_at: DateTime.add(DateTime.utc_now(), -7200)])
    end

    page = html_response(post(conn, "/sign_in", %{"email" => email}), 200)
    assert page =~ "We emailed a link instead." and not (page =~ ~s(name="code"))
    assert %{"sent" => true, "message" => message} = reply = json_response(post(conn, "/api/sign_in", %{"email" => email}), 200)
    assert message =~ "We emailed a link instead." and not Map.has_key?(reply, "dev_code")
  end
end
