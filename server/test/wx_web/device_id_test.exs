defmodule WxWeb.DeviceIdTest do
  @moduledoc "Signing in again on a device replaces its last sign-in (Wx.Accounts.put_device/2), by every way in."
  use WxWeb.ConnCase, async: true

  import Ecto.Query
  import Wx.SyncHelpers
  alias Wx.{Accounts, Security, SignIn, UUIDv7}

  defp names(user), do: user |> Security.devices() |> Enum.map(& &1.name) |> Enum.sort()

  defp sign_in(user, device, id) do
    {:ok, %{code: code}} = SignIn.start(user.email)
    body = %{email: user.email, code: code, device: device} |> Map.merge(if(id, do: %{device_id: id}, else: %{}))
    build_conn() |> post("/api/sign_in/verify", body) |> json_response(200) |> Map.fetch!("token")
  end

  test "the same device again replaces its sign-in: the old token stops working and its sockets close" do
    ann = user!("ann")
    id = UUIDv7.generate()
    old = sign_in(ann, "iPhone", id)
    push = Wx.Repo.one!(from t in Wx.ApiToken, where: t.token_hash == ^Accounts.hash_token(old), select: t.id)
    WxWeb.Endpoint.subscribe("token_socket:" <> WxWeb.UserSocket.token_id(old))
    Phoenix.PubSub.subscribe(Wx.PubSub, Wx.Api.Broadcast.topic(ann.id))

    new = sign_in(ann, "iPhone 16 Pro", String.upcase(id))
    assert names(ann) == ["iPhone 16 Pro"]
    assert Accounts.user_for_token(old) == nil
    assert Accounts.user_for_token(new).id == ann.id
    refute Wx.Repo.get(Wx.ApiToken, push)
    assert_receive %Phoenix.Socket.Broadcast{event: "disconnect"}
    assert_receive {:wx_change, _}
  end

  test "another device, another person on the same device, and one without an id each stay" do
    ann = user!("ann")
    bob = user!("bob")
    id = UUIDv7.generate()
    tokens = [sign_in(ann, "iPhone", id), sign_in(ann, "Ann's Mac", UUIDv7.generate()), sign_in(ann, "old iPhone", nil), sign_in(ann, "old iPhone", nil), sign_in(ann, "odd", "not an id")]
    theirs = sign_in(bob, "iPhone", id)
    assert names(ann) == ["Ann's Mac", "iPhone", "odd", "old iPhone", "old iPhone"]
    assert Enum.all?(tokens, &(Accounts.user_for_token(&1).id == ann.id))
    assert Accounts.user_for_token(theirs).id == bob.id
  end

  test "a sign-in that fails replaces nothing" do
    ann = user!("ann")
    id = UUIDv7.generate()
    token = sign_in(ann, "iPhone", id)
    {:ok, _} = SignIn.start(ann.email)
    assert build_conn() |> post("/api/sign_in/verify", %{email: ann.email, code: "wrong", device_id: id}) |> json_response(401)
    assert Accounts.user_for_token(token).id == ann.id
  end

  test "a sign-in link takes the id too" do
    ann = user!("ann")
    id = UUIDv7.generate()
    old = sign_in(ann, "iPhone", id)
    {:ok, %{link: link}} = SignIn.for_device(ann)
    token = link |> String.split("/") |> List.last()
    assert build_conn() |> post("/api/sign_in/link", %{token: token, device: "iPhone", device_id: id}) |> json_response(200)
    assert names(ann) == ["iPhone"]
    assert Accounts.user_for_token(old) == nil
  end

  test "a browser keeps its own in a cookie that outlasts the session" do
    ann = user!("ann")

    web = fn conn ->
      {:ok, %{code: code}} = SignIn.start(ann.email)
      post(conn, "/sign_in/verify", %{"email" => ann.email, "code" => code})
    end

    first = web.(build_conn())
    cookie = first.resp_cookies["_wx_device"]
    assert UUIDv7.valid?(cookie.value) and cookie.http_only and cookie.max_age > 300 * 86_400

    # The browser was quit: its session is gone, the cookie isn't.
    again = build_conn() |> put_req_cookie("_wx_device", cookie.value) |> web.()
    assert again.resp_cookies["_wx_device"].value == cookie.value
    assert length(Security.devices(ann)) == 1
    assert Accounts.user_for_token(Plug.Conn.get_session(first, :token)) == nil
    assert Accounts.user_for_token(Plug.Conn.get_session(again, :token)).id == ann.id

    web.(build_conn())
    assert length(Security.devices(ann)) == 2
  end
end
