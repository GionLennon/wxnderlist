defmodule WxWeb.ConfirmLinksTest do
  @moduledoc """
  Links in emails and invite links: opening one (a GET:
  mail scanners do, and another site can send a browser to one) changes nothing; the
  page's button (a POST with its forgery token) does.
  """
  use WxWeb.ConnCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Repo, UserEmails}
  alias Wx.Api.Router

  defp sign_in(conn, user), do: conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(user, "Web"))

  defp emails(user), do: user |> UserEmails.list() |> Enum.map(& &1.email)

  describe "adding an email" do
    setup do
      mallory = user!("mallory")
      {:ok, %{link: "/account/emails/" <> token}} = UserEmails.start(mallory, "victim@corp.example")
      %{mallory: mallory, token: token, path: "/account/emails/" <> token}
    end

    test "opening the link adds nothing, signed out or as anyone else; it isn't the address's owner who confirms", %{mallory: mallory, path: path, token: token} do
      # A mail scanner (no session): to sign in, nothing added.
      conn = get(build_conn(), path)
      assert redirected_to(conn) == "/sign_in"
      assert get_session(conn, :confirm_to) == path
      # The address's owner, signed in to their own account: told it's another account's.
      victim = user!("victim")
      assert get(sign_in(build_conn(), victim), path) |> html_response(200) =~ "This link is for another account"
      assert redirected_to(post(sign_in(build_conn(), victim), path)) == "/app/settings/account"
      assert {:error, {:invalid, "This link is for another account" <> _}} = UserEmails.confirm(victim, token)
      refute "victim@corp.example" in emails(mallory)
      refute "victim@corp.example" in emails(victim)
    end

    test "signed in as the account that asked: a page, and its button adds it", %{mallory: mallory, path: path} do
      conn = sign_in(build_conn(), mallory)
      html = conn |> get(path) |> html_response(200)
      assert html =~ ~s(id="confirm-email") and html =~ ~s(action="#{path}") and html =~ ~s(name="_csrf_token")
      refute "victim@corp.example" in emails(mallory)

      assert redirected_to(post(conn, path)) == "/app/settings/account"
      assert "victim@corp.example" in emails(mallory)
    end

    test "signing in from the link comes back to its page", %{mallory: mallory, path: path} do
      conn = get(build_conn(), path)
      {:ok, %{code: code}} = Wx.SignIn.start(mallory.email)
      conn = post(recycle(conn), "/sign_in/verify", %{"email" => mallory.email, "code" => code})
      assert redirected_to(conn) == path
    end

    test "the email doesn't name whoever asked (anyone can type any name)", %{mallory: mallory} do
      email = Wx.Emails.add_email("x@corp.example", "https://wx.example/account/emails/t")
      refute email.text_body =~ mallory.name
    end

    test "the POST needs the page's forgery token", %{mallory: mallory, path: path} do
      conn = Plug.Test.conn(:post, path) |> Plug.Test.init_test_session(%{token: Wx.Accounts.issue_token(mallory, "Web")})
      assert_error_sent 403, fn -> WxWeb.Endpoint.call(conn, []) end
      refute "victim@corp.example" in emails(mallory)
    end
  end

  describe "the emailed sign-in link" do
    test "opening it signs nobody in and uses nothing up; its button signs in" do
      {:ok, %{link: link}} = Wx.SignIn.start("linked@example.com")
      conn = get(build_conn(), "/sign_in/#{link}", %{"return_to" => "/app/settings"})
      html = html_response(conn, 200)
      assert html =~ ~s(id="sign-in-link") and html =~ ~s(name="return_to")
      assert get_session(conn, :token) == nil
      assert Wx.SignIn.link_live?(link)

      conn = post(build_conn(), "/sign_in/#{link}", %{"return_to" => "/app/settings"})
      assert redirected_to(conn) == "/welcome"
      assert get_session(conn, :token)
      refute Wx.SignIn.link_live?(link)
      assert post(build_conn(), "/sign_in/#{link}") |> html_response(200) =~ "expired or was already used"
    end

    test "can't be used to sign a browser in from another site (the POST needs the page's forgery token)" do
      {:ok, %{link: link}} = Wx.SignIn.start("attacker@example.com")
      assert_error_sent 403, fn -> WxWeb.Endpoint.call(Plug.Test.conn(:post, "/sign_in/#{link}") |> Plug.Test.init_test_session(%{}), []) end
      assert Wx.SignIn.link_live?(link)
    end
  end

  describe "an invite link" do
    setup do
      ann = user!("ann")
      list = list!(ann, "Trip")
      {:ok, %{link: link}} = Router.call("POST", "invite_links", %{"list_id" => list.id}, ann)
      %{ann: ann, list: list, path: "/join/" <> link.token}
    end

    test "opening it joins nothing and tells nobody; the page's button joins", %{ann: ann, list: list, path: path} do
      bob = user!("bob")
      conn = sign_in(build_conn(), bob)
      html = conn |> get(path) |> html_response(200)
      assert html =~ ~s(id="join") and html =~ "Trip"
      refute Repo.get_by(Wx.ListMembership, list_id: list.id, user_id: bob.id)
      refute Enum.any?(Wx.Security.events(ann), &(&1.kind == "someone_joined_by_link"))

      assert redirected_to(post(conn, path)) == "/app/lists/#{list.id}"
      assert %{status: "accepted"} = Repo.get_by(Wx.ListMembership, list_id: list.id, user_id: bob.id)
    end

    test "the POST needs the page's forgery token", %{list: list, path: path} do
      bob = user!("bob")
      conn = Plug.Test.conn(:post, path) |> Plug.Test.init_test_session(%{token: Wx.Accounts.issue_token(bob, "Web")})
      assert_error_sent 403, fn -> WxWeb.Endpoint.call(conn, []) end
      refute Repo.get_by(Wx.ListMembership, list_id: list.id, user_id: bob.id)
    end
  end
end
