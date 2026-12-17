defmodule WxWeb.EmailedInvitationJoinTest do
  @moduledoc """
  Emailed invitations (Wx.InviteLinks): the sharing sheet's Waiting to Join (who hasn't used
  theirs yet, and cancelling one), and opening one signed out, which makes the account for
  the address it went to, signs in and joins, without asking for the address again.
  """
  use WxWeb.ConnCase, async: false
  use Oban.Testing, repo: Wx.Repo

  import Wx.SyncHelpers
  import Ecto.Query, only: [from: 2]
  import Phoenix.LiveViewTest
  alias Wx.{InviteLink, InviteLinks, Repo, User, UUIDv7}
  alias Wx.Api.Router

  defp invite(by, list, email), do: Router.call("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => list.id, "email" => email}, by)
  defp waiting(user, list), do: Router.call("GET", "invite_links/emailed", %{"list_id" => list.id}, user)
  defp token_for(email), do: Repo.one!(from l in InviteLink, where: l.email == ^email) |> InviteLinks.emailed_url() |> String.split("/join/") |> List.last()
  defp people, do: Repo.aggregate(User, :count)

  test "who can invite sees who hasn't joined yet; the sender, owners and admins cancel; joining or cancelling takes it off" do
    ann = user!("ann")
    bob = user!("bob")
    cy = user!("cy")
    list = list!(ann, "Trip")
    share!(ann, list, bob, "editor")
    share!(ann, list, cy, "editor")
    # An editor allowed to invite (bob), and one who isn't (cy).
    Repo.update_all(from(m in Wx.ListMembership, where: m.list_id == ^list.id and m.user_id == ^bob.id), set: [can_invite: true])
    {:ok, _} = invite(bob, list, "new.one@example.com")
    {:ok, _} = invite(ann, list, "new.two@example.com")
    [one_token, two_token] = Enum.map(~w(new.one@example.com new.two@example.com), &token_for/1)

    assert {:ok, %{emailed: [%{email: "new.one@example.com", can_cancel: true}, %{email: "new.two@example.com", can_cancel: true}]}} = waiting(ann, list)
    # An editor sees them all, and cancels only their own.
    assert {:ok, %{emailed: [%{email: "new.one@example.com", can_cancel: true}, %{email: "new.two@example.com", can_cancel: false} = two]}} = waiting(bob, list)
    assert {:error, 403, _} = Router.call("DELETE", "invite_links/#{two.id}", %{}, bob)
    # An editor who can't invite sees none.
    assert {:error, 403, _} = waiting(cy, list)

    {:ok, %{emailed: [one, _]}} = waiting(bob, list)
    assert {:ok, _} = Router.call("DELETE", "invite_links/#{one.id}", %{}, bob)
    assert {:error, :not_found} = InviteLinks.peek(one_token)
    assert {:ok, %{emailed: [%{email: "new.two@example.com"}]}} = waiting(ann, list)

    # Used: off the list.
    assert {:ok, _} = InviteLinks.join(user!("dee"), two_token)
    assert {:ok, %{emailed: []}} = waiting(ann, list)
  end

  test "an invitation to someone who blocked you waits like any other, and cancels like one" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    {:ok, _} = Router.call("POST", "blocks", %{"id" => UUIDv7.generate(), "blocked_user_id" => ann.id}, bob)
    {:ok, _} = invite(ann, list, bob.email)
    {:ok, _} = invite(ann, list, "nobody@example.com")
    assert {:ok, %{emailed: [blocked, %{email: "nobody@example.com"}]}} = waiting(ann, list)
    assert blocked.email == bob.email and blocked.can_cancel
    assert {:ok, _} = Router.call("DELETE", "invite_links/#{blocked.id}", %{}, ann)
    assert {:ok, %{emailed: [%{email: "nobody@example.com"}]}} = waiting(ann, list)
  end

  test "opened signed out, it asks, then makes the account for that address, signs in and joins", %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Groceries")
    {:ok, _} = invite(ann, list, "new.person@example.com")
    token = token_for("new.person@example.com")
    count = people()

    # Opening it asks first (another site can send a browser to a link) and makes nothing.
    page = conn |> get("/join/" <> token) |> html_response(200)
    assert page =~ "Join “Groceries”?"
    assert page =~ "new.person@example.com"
    assert people() == count

    conn = post(conn, "/join/" <> token)
    # A new account's name is a guess: it asks for one, then goes to the list.
    assert redirected_to(conn) == "/welcome"
    assert get_session(conn, :after_name) == "/app/lists/#{list.id}"
    user = Repo.get_by!(User, email: "new.person@example.com")
    assert Wx.Accounts.user_for_token(get_session(conn, :token)).id == user.id
    assert Repo.exists?(from m in Wx.ListMembership, where: m.list_id == ^list.id and m.user_id == ^user.id and m.status == "accepted" and is_nil(m.deleted_at))
    assert people() == count + 1

    # Once: again, signed out, it goes to signing in and makes nobody.
    assert build_conn() |> post("/join/" <> token) |> redirected_to() == "/sign_in"
    assert people() == count + 1
  end

  test "an address that has an account by now signs in as usual (with the link it joins after)", %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Groceries")
    {:ok, _} = invite(ann, list, "later@example.com")
    token = token_for("later@example.com")
    _made_since = Wx.Accounts.create_user(%{"email" => "later@example.com", "name" => "Lee"})
    count = people()
    assert conn |> get("/join/" <> token) |> redirected_to() == "/sign_in"
    assert build_conn() |> post("/join/" <> token) |> redirected_to() == "/sign_in"
    assert people() == count
  end

  test "a shared link never makes an account", %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Groceries")
    {:ok, link} = InviteLinks.create(ann, %{"list_id" => list.id})
    %{token: token} = InviteLinks.json(link)
    count = people()
    assert conn |> get("/join/" <> token) |> redirected_to() == "/sign_in"
    assert build_conn() |> post("/join/" <> token) |> redirected_to() == "/sign_in"
    assert people() == count
  end

  test "the web's sharing panel lists who hasn't joined yet, and cancels one" do
    ann = user!("ann")
    list = list!(ann, "Groceries")
    {:ok, _} = invite(ann, list, "new.person@example.com")
    token = token_for("new.person@example.com")
    conn = build_conn() |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(ann, "Web"))
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    view |> element("button.wx-share", "Share") |> render_click()
    assert view |> element("#waiting-#{list.id}") |> render() =~ "new.person@example.com"
    [%{id: id}] = Repo.all(from l in InviteLink, where: l.email == "new.person@example.com")
    view |> element("#cancel-waiting-#{id}") |> render_click()
    refute has_element?(view, "#waiting-#{list.id}")
    assert {:error, :not_found} = InviteLinks.peek(token)
  end
end
