defmodule Wx.UserEmailsTest do
  @moduledoc "More than one email per account: add by link, sign in and get invited with any, remove all but the last."
  use Wx.DataCase, async: false
  import Swoosh.TestAssertions
  import Wx.SyncHelpers
  alias Wx.{Repo, UserEmails, Api.Router}

  setup do
    {:ok, ann: user!("ann"), bob: user!("bob")}
  end

  defp add!(user, email) do
    assert {:ok, %{sent: true, link: "/account/emails/" <> token}} = UserEmails.start(user, email)
    assert {:ok, _, ^email} = UserEmails.confirm(user, token)
  end

  test "adding: a link to the new address; it's added only once it's confirmed, signed in as that account", %{ann: ann, bob: bob} do
    assert {:ok, %{sent: true, link: "/account/emails/" <> token}} = UserEmails.start(ann, "Ann@Work.example")
    assert_email_sent(to: "ann@work.example", subject: "Add this email to your Wxnderlist account")
    assert UserEmails.list(ann) == [%{email: ann.email, main: true}]

    assert {:ok, ann.id, "ann@work.example"} == UserEmails.peek(token)
    assert {:error, {:invalid, _}} = UserEmails.confirm(bob, token)
    assert {:ok, _, "ann@work.example"} = UserEmails.confirm(ann, token)
    assert UserEmails.list(ann) == [%{email: ann.email, main: true}, %{email: "ann@work.example", main: false}]
    # Confirming again changes nothing.
    assert {:ok, _, "ann@work.example"} = UserEmails.confirm(ann, token)
    assert length(UserEmails.list(ann)) == 2

    assert {:error, {:invalid, _}} = UserEmails.confirm(ann, "forged")
  end

  test "every email signs in and finds invitations", %{ann: ann, bob: bob} do
    add!(ann, "ann@work.example")
    assert Wx.Accounts.get_user_by_email("ANN@work.example").id == ann.id

    list = list!(bob, "Trip")
    {:ok, _} = Wx.Memberships.invite(bob, %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "email" => "ann@work.example", "role" => "editor"})
    assert Enum.any?(Wx.Sync.Reads.memberships_for_user(ann), &(&1.list_id == list.id))
  end

  test "an email on another account can't be added; ten at most", %{ann: ann, bob: bob} do
    assert {:error, {:invalid, "That email is already on another account."}} = UserEmails.start(ann, bob.email)
    add!(bob, "bob@work.example")
    assert {:error, {:invalid, "That email is already on another account."}} = UserEmails.start(ann, "bob@work.example")
    assert {:error, {:invalid, _}} = UserEmails.start(ann, "not an email")

    for i <- 1..9, do: add!(ann, "ann#{i}@x.example")
    assert {:error, {:invalid, "An account can have 10 emails at most."}} = UserEmails.start(ann, "ann10@x.example")
  end

  test "removing: never the last; the main one hands over to the next", %{ann: ann} do
    assert {:error, {:invalid, "That's your only email: add another one first."}} = UserEmails.remove(ann, ann.email)
    add!(ann, "ann@work.example")
    add!(ann, "ann@home.example")

    assert {:ok, %{removed: "ann@home.example"}} = UserEmails.remove(ann, "ann@home.example")
    assert {:ok, %Wx.Sync.Result{}} = UserEmails.remove(ann, ann.email)
    ann = Repo.get!(Wx.User, ann.id)
    assert ann.email == "ann@work.example"
    assert UserEmails.list(ann) == [%{email: "ann@work.example", main: true}]
    assert Wx.Accounts.get_user_by_email(ann.email).id == ann.id
  end

  test "the API: list, add, remove", %{ann: ann} do
    assert {:ok, %{emails: [%{main: true}], max: 10, apple: false}} = Router.call("GET", "users/#{ann.id}/emails", %{}, ann)
    assert {:ok, %{sent: true}} = Router.call("POST", "users/#{ann.id}/emails", %{"email" => "ann@work.example"}, ann)
    assert {:error, 422, _} = Router.call("POST", "users/#{ann.id}/emails", %{"email" => "nope"}, ann)
    assert {:error, 422, _} = Router.call("DELETE", "users/#{ann.id}/emails", %{"email" => ann.email}, ann)
  end

  test "deleting the account frees its emails", %{ann: ann} do
    add!(ann, "ann@work.example")
    UserEmails.delete_all(ann.id)
    assert Wx.Accounts.get_user_by_email("ann@work.example") == nil
  end
end
