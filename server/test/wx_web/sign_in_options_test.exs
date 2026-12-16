defmodule WxWeb.SignInOptionsTest do
  @moduledoc "What the server tells the apps before anyone signs in, and no Sign in with Apple on a self-hosted one."
  use WxWeb.ConnCase, async: false
  import Wx.SyncHelpers

  # Settings these tests change, put back after.
  setup do
    for key <- [:self_hosted, :apple_services_id, :dev_auth, :apple_keys, Wx.Mailer] do
      before = Application.fetch_env(:wxnderlist, key)

      on_exit(fn ->
        case before do
          {:ok, value} -> Application.put_env(:wxnderlist, key, value)
          :error -> Application.delete_env(:wxnderlist, key)
        end
      end)
    end

    Application.put_env(:wxnderlist, :apple_services_id, "com.example.wxnderlist.signin")
  end

  defp self_hosted(on), do: Application.put_env(:wxnderlist, :self_hosted, on)
  defp options, do: build_conn() |> get("/api/sign_in/options") |> json_response(200)

  defp apple_token(claims) do
    private = :public_key.generate_key({:rsa, 2048, 65537})
    {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = private
    number = &Base.url_encode64(:binary.encode_unsigned(&1), padding: false)
    Application.put_env(:wxnderlist, :apple_keys, [%{"kty" => "RSA", "kid" => "k", "n" => number.(n), "e" => number.(e)}])
    part = &Base.url_encode64(Jason.encode!(&1), padding: false)
    claims = Map.merge(%{"iss" => "https://appleid.apple.com", "aud" => "app.wxlist", "exp" => System.system_time(:second) + 600, "email_verified" => true}, claims)
    input = part.(%{"alg" => "RS256", "kid" => "k"}) <> "." <> part.(claims)
    input <> "." <> Base.url_encode64(:public_key.sign(input, :sha256, private), padding: false)
  end

  test "every way to sign in, by default" do
    assert options() == %{"apple" => true, "apple_web" => true, "email_codes" => true, "new_accounts" => true, "try_without_account" => true}
  end

  test "no email codes when the server sends no email" do
    Application.put_env(:wxnderlist, :dev_auth, false)
    assert options()["email_codes"]
    Application.put_env(:wxnderlist, Wx.Mailer, adapter: Swoosh.Adapters.Logger)
    refute options()["email_codes"]
  end

  test "self-hosted: no Apple and no guests, whatever else is set" do
    self_hosted(true)
    assert options() == %{"apple" => false, "apple_web" => false, "email_codes" => true, "new_accounts" => false, "try_without_account" => false}
    assert build_conn() |> post("/api/try", %{}) |> json_response(404)
    refute build_conn() |> get("/sign_in") |> html_response(200) =~ "apple-sign-in"
    assert build_conn() |> get("/auth/apple") |> response(404)
  end

  test "a good Apple token signs in here, and is refused on a self-hosted server, also for someone who has an account" do
    ann = user!("ann")
    token = apple_token(%{"sub" => "ann-apple", "email" => ann.email})

    self_hosted(true)
    assert %{"message" => message} = build_conn() |> post("/api/sign_in/apple", %{"identity_token" => token}) |> json_response(404)
    assert message =~ "doesn't have Sign in with Apple"
    assert build_conn() |> post("/api/sign_in/apple/web", %{"code" => "c", "verifier" => "v"}) |> json_response(404)
    assert {:error, {:invalid, ^message}} = Wx.UserEmails.link_apple(ann, token)
    assert Wx.Repo.get!(Wx.User, ann.id).apple_sub == nil

    self_hosted(false)
    assert %{"user_id" => id} = build_conn() |> post("/api/sign_in/apple", %{"identity_token" => token}) |> json_response(200)
    assert id == ann.id
  end
end
