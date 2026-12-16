defmodule Wx.NoEmailTest do
  @moduledoc "A server that sends no email: sign-in links, and codes from a device you're signed in on."
  use WxWeb.ConnCase, async: false
  import Wx.SyncHelpers
  alias Wx.SignIn

  setup do
    mailer = Application.get_env(:wxnderlist, Wx.Mailer)
    Application.put_env(:wxnderlist, Wx.Mailer, adapter: Swoosh.Adapters.Logger)
    Application.put_env(:wxnderlist, :dev_auth, false)

    on_exit(fn ->
      Application.put_env(:wxnderlist, Wx.Mailer, mailer)
      Application.put_env(:wxnderlist, :dev_auth, true)
    end)
  end

  defp path(url), do: URI.parse(url).path

  test "a link from the person running the server makes an account, once", %{conn: conn} do
    {:ok, url} = SignIn.link_for(" New@Example.com ")
    # A new account: asked its name first.
    # Opening it shows a button; the button signs in.
    assert conn |> get(path(url)) |> html_response(200) =~ ~s(id="sign-in-link")
    assert conn |> post(path(url)) |> redirected_to() == "/welcome"
    assert Wx.Accounts.get_user_by_email("new@example.com")
    assert build_conn() |> post(path(url)) |> html_response(200) =~ "already used"
    assert build_conn() |> get(path(url)) |> html_response(200) =~ "already used"
  end

  test "a link works for two days, not three", %{conn: conn} do
    {:ok, url} = SignIn.link_for("ann@example.com")
    Wx.Repo.update_all(SignIn.Request, set: [expires_at: DateTime.add(DateTime.utc_now(), 60)])
    assert conn |> post(path(url)) |> redirected_to() == "/welcome"
    {:ok, _} = SignIn.link_for("bob@example.com")
    r = Wx.Repo.get_by!(SignIn.Request, email: "bob@example.com")
    assert_in_delta DateTime.diff(r.expires_at, DateTime.utc_now(), :hour), 48, 1
  end

  test "a link that lasts days has no 6-digit code to guess" do
    {:ok, _} = SignIn.link_for("ann@example.com")
    [r] = Wx.Repo.all(SignIn.Request)
    codes = for n <- 0..999_999, into: MapSet.new(), do: :crypto.hash(:sha256, n |> Integer.to_string() |> String.pad_leading(6, "0"))
    refute MapSet.member?(codes, r.code_hash)
  end

  test "asking for a code says there's no email, and doesn't show one", %{conn: conn} do
    html = conn |> post("/sign_in", %{"email" => "ann@example.com"}) |> html_response(200)
    assert html =~ "no-email"
    refute html =~ "the code is"
    reply = build_conn() |> post("/api/sign_in", %{"email" => "ann@example.com"}) |> json_response(200)
    assert reply["sent"] == false and reply["message"] =~ "doesn't send email"
    refute Map.has_key?(reply, "dev_code")
  end

  test "a code from a signed-in device signs in another, even after it asked the server for one" do
    ann = user!("ann")
    {:ok, code} = SignIn.code_for(ann)
    {:ok, %{sent: false}} = SignIn.start(ann.email)
    assert {:ok, %{user: %{id: id}}} = SignIn.finish(ann.email, code)
    assert id == ann.id
    assert {:error, :expired} = SignIn.finish(ann.email, code)
  end

  test "deleting your account still works: the code shows in the app" do
    ann = user!("ann")
    {:ok, %{dev_code: code}} = Wx.Api.Router.call("POST", "users/#{ann.id}/deletion_code", %{}, ann)
    assert {:ok, %{deleted: true}} = Wx.Api.Router.call("DELETE", "users/#{ann.id}", %{"code" => code}, ann)
  end
end
