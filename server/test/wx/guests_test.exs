defmodule Wx.GuestsTest do
  @moduledoc "Trying it without an account (Wx.Guests)."
  use WxWeb.ConnCase, async: false
  import Ecto.Query
  import Swoosh.TestAssertions
  import Wx.SyncHelpers
  alias Wx.{Accounts, Guests, Repo, SignIn, User, UUIDv7}
  alias Wx.Api.Router

  defp guest!(ip \\ {10, 1, 1, System.unique_integer([:positive]) |> rem(250)}) do
    {:ok, %{user: user, token: token}} = Guests.create(ip, device: "iPhone")
    {user, token}
  end

  defp id, do: UUIDv7.generate()
  defp post!(path, params, user), do: Router.call("POST", path, Map.put_new(params, "id", id()), user)

  test "a new guest can do everything that needs nobody else, on their token", %{conn: conn} do
    reply = conn |> post("/api/try", %{"device" => "iPhone"}) |> json_response(200)
    user = Accounts.user_for_token(reply["token"])
    assert user.id == reply["user_id"] and Guests.guest?(user)
    assert {:ok, %{object: list}} = post!("lists", %{"title" => "Trip"}, user)
    assert {:ok, _} = post!("tasks", %{"list_id" => list.id, "title" => "Pack"}, user)
    # Like anyone new: an Inbox and the sample list.
    assert Repo.aggregate(from(m in Wx.ListMembership, where: m.user_id == ^user.id), :count) >= 3
    refute_email_sent()
  end

  test "off means off", %{conn: conn} do
    Application.put_env(:wxnderlist, :try_without_account, false)
    on_exit(fn -> Application.put_env(:wxnderlist, :try_without_account, true) end)
    assert conn |> post("/api/try", %{}) |> json_response(404)
    assert %{"try_without_account" => false} = build_conn() |> get("/api/sign_in/options") |> json_response(200)
  end

  describe "not too many" do
    # Tests make many guests from few addresses, so the suite has room (config/test.exs); here, the real five.
    setup do
      rates = Application.get_env(:wxnderlist, :rates)
      Application.put_env(:wxnderlist, :rates, Map.put(rates, :guest, %{network: %{seconds: 86_400, max: 5}}))
      on_exit(fn -> Application.put_env(:wxnderlist, :rates, rates) end)
    end

    test "five a day from one network, counted separately for others", %{conn: conn} do
      ask = fn ip -> %{conn | remote_ip: ip} |> post("/api/try", %{}) |> Map.get(:status) end
      assert Enum.map(1..6, fn _ -> ask.({1, 2, 3, 4}) end) == [200, 200, 200, 200, 200, 429]
      assert ask.({1, 2, 3, 5}) == 200
      # IPv6: a home has a whole /64.
      assert Enum.map(1..6, fn n -> ask.({0x2001, 1, 2, 3, 0, 0, 0, n}) end) == [200, 200, 200, 200, 200, 429]
      assert Wx.Rates.all().guest.everyone.max == 2000
    end

    test "the visitor's address comes from a header only when the server was told to trust it", %{conn: conn} do
      ask = fn n -> %{conn | remote_ip: {9, 9, 9, 9}} |> put_req_header("fly-client-ip", "5.5.5.#{n}") |> post("/api/try", %{}) |> Map.get(:status) end
      assert Enum.map(1..6, ask) == [200, 200, 200, 200, 200, 429]
      Application.put_env(:wxnderlist, :client_ip_header, "fly-client-ip")
      on_exit(fn -> Application.delete_env(:wxnderlist, :client_ip_header) end)
      assert Enum.map(1..6, ask) == [200, 200, 200, 200, 200, 200]
    end

    test "no address is kept, even in memory" do
      guest!({77, 66, 55, 44})
      refute inspect(:ets.tab2list(:wx_rates), limit: :infinity) =~ "77, 66, 55, 44"
    end
  end

  describe "adding an email" do
    test "keeps the account, everything in it, and the device signed in" do
      {guest, token} = guest!()
      {:ok, %{object: list}} = post!("lists", %{"title" => "Trip"}, guest)
      root = Wx.Sync.Reads.root(guest).revision
      {:ok, %{dev_code: code}} = Router.call("POST", "users/#{guest.id}/email_code", %{"email" => "New.Person@example.com"}, guest)
      assert_email_sent(fn mail -> assert mail.subject =~ code end)
      assert {:ok, %{object: user}} = Router.call("POST", "users/#{guest.id}/email", %{"email" => "new.person@example.com", "code" => code}, guest)
      assert {user.id, user.email, user.name} == {guest.id, "new.person@example.com", "New.person"}
      me = Accounts.user_for_token(token)
      refute Guests.guest?(me)
      assert Wx.Sync.Reads.readable_list?(me, list.id)
      # Other devices' walks find it.
      assert Wx.Sync.Reads.root(me).revision > root
      # And signing in with that email finds the same account.
      {:ok, %{code: code}} = SignIn.start("new.person@example.com")
      assert {:ok, %{user: %{id: id}, new_user: false}} = SignIn.finish("new.person@example.com", code)
      assert id == guest.id
    end

    test "a wrong or old code changes nothing" do
      {guest, _} = guest!()
      {:ok, %{dev_code: code}} = Router.call("POST", "users/#{guest.id}/email_code", %{"email" => "a@example.com"}, guest)
      wrong = if code == "000000", do: "111111", else: "000000"
      assert {:error, 422, %{error: "wrong_code"}} = Router.call("POST", "users/#{guest.id}/email", %{"email" => "a@example.com", "code" => wrong}, guest)
      # A code for one address doesn't prove another.
      assert {:error, 422, %{error: "expired"}} = Router.call("POST", "users/#{guest.id}/email", %{"email" => "b@example.com", "code" => code}, guest)
      assert Guests.guest?(Repo.get!(User, guest.id))
      assert {:ok, _} = Router.call("POST", "users/#{guest.id}/email", %{"email" => "a@example.com", "code" => code}, guest)
      assert {:error, 422, %{error: "invalid"}} = Router.call("POST", "users/#{guest.id}/email", %{"email" => "c@example.com", "code" => code}, Repo.get!(User, guest.id))
    end

    test "an address with an account can't be taken, and only its reader learns it has one" do
      ann = user!("ann")
      {guest, _} = guest!()
      # Asking says the same for any address.
      {:ok, taken} = Router.call("POST", "users/#{guest.id}/email_code", %{"email" => ann.email}, guest)
      {:ok, free} = Router.call("POST", "users/#{guest.id}/email_code", %{"email" => "free@example.com"}, guest)
      assert Map.delete(taken, :dev_code) == Map.delete(free, :dev_code)
      assert {:error, 422, %{message: message}} = Router.call("POST", "users/#{guest.id}/email", %{"email" => ann.email, "code" => taken.dev_code}, guest)
      assert message =~ "already has an account"
      assert Guests.guest?(Repo.get!(User, guest.id))
      assert Repo.get!(User, ann.id).email == ann.email
    end

    test "nobody can do it to someone else's account" do
      {guest, _} = guest!()
      bob = user!("bob")
      assert {:error, 404, _} = Router.call("POST", "users/#{guest.id}/email_code", %{"email" => "a@example.com"}, bob)
      assert {:error, 404, _} = Router.call("POST", "users/#{guest.id}/email", %{"email" => "a@example.com", "code" => "123456"}, bob)
      # Nor swap the email of a full account.
      assert {:error, 422, _} = Router.call("POST", "users/#{bob.id}/email_code", %{"email" => "a@example.com"}, bob)
    end

    test "a made-up Apple token isn't believed" do
      {guest, _} = guest!()
      assert {:error, 422, _} = Router.call("POST", "users/#{guest.id}/apple", %{"identity_token" => "a.b.c"}, guest)
      assert {:error, 422, _} = Router.call("POST", "users/#{guest.id}/apple", %{}, guest)
    end
  end

  test "sharing waits for an email, and so do agents (an agent shares for its person)" do
    ann = user!("ann")
    {guest, _} = guest!()
    {:ok, %{object: list}} = post!("lists", %{"title" => "Trip"}, guest)
    {:ok, %{object: folder}} = post!("shared_folders", %{"title" => "Home"}, guest)
    says = fn {:error, 422, %{message: message}} -> assert message =~ "Add your email" end
    says.(post!("list_memberships", %{"list_id" => list.id, "email" => ann.email}, guest))
    says.(post!("folder_memberships", %{"shared_folder_id" => folder.id, "email" => ann.email}, guest))
    says.(Router.call("POST", "invite_links", %{"list_id" => list.id}, guest))
    says.(Router.call("POST", "invite_links/join", %{"token" => "anything"}, guest))
    assert {:error, {:invalid, "Add your email" <> _}} = Wx.Agents.create(guest, "Claude")
  end

  test "nobody can sign in as a guest, an agent or a deleted account by its stand-in address" do
    {guest, _} = guest!()
    {:ok, %{agent: claude}} = Wx.Agents.create(user!("ann"), "Claude")

    for email <- [guest.email, claude.email, "deleted-x@deleted.invalid"] do
      assert {:error, {:invalid, _}} = SignIn.start(email)
      assert {:error, {:invalid, _}} = SignIn.link_for(email)
    end
  end

  test "deleting the account works without email: the code shows in the app" do
    Application.put_env(:wxnderlist, :dev_auth, false)
    on_exit(fn -> Application.put_env(:wxnderlist, :dev_auth, true) end)
    {guest, _} = guest!()
    {:ok, %{dev_code: code}} = Router.call("POST", "users/#{guest.id}/deletion_code", %{}, guest)
    refute_email_sent()
    assert {:ok, %{deleted: true}} = Router.call("DELETE", "users/#{guest.id}", %{"code" => code}, guest)
  end

  test "guests no device has used for 90 days are deleted; nobody else is" do
    old = DateTime.add(DateTime.utc_now(), -91 * 86_400)
    [{gone, _}, {back, _}, {new, _}] = for n <- 1..3, do: guest!({10, 2, 2, n})
    ann = user!("ann")
    Accounts.issue_token(ann)
    everyone = [gone.id, back.id, ann.id]
    Repo.update_all(from(u in User, where: u.id in ^everyone), set: [created_at: old])
    Repo.update_all(from(t in Wx.ApiToken, where: t.user_id in ^everyone), set: [created_at: old, last_used_at: old])
    Repo.update_all(from(t in Wx.ApiToken, where: t.user_id == ^back.id), set: [last_used_at: DateTime.utc_now()])
    :ok = Wx.Guests.Sweeper.perform(%Oban.Job{})
    assert Repo.get!(User, gone.id).deleted_at
    for u <- [back, new, ann], do: refute(Repo.get!(User, u.id).deleted_at, u.name)
  end
end
