defmodule Wx.AccountDeletionTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  import Swoosh.TestAssertions
  alias Wx.{AccountDeletion, Repo, User}
  alias Wx.Api.Router

  test "deleting takes the code from your email" do
    ann = user!("ann")
    list!(ann, "Trip")

    assert {:ok, %{sent: true, email: email}} = Router.call("POST", "users/#{ann.id}/deletion_code", %{}, ann)
    assert email == ann.email
    assert_email_sent(fn mail -> assert mail.subject =~ "delete your Wxnderlist account" end)

    # Without the code, or with the wrong one, nothing happens.
    assert {:error, 422, %{error: "invalid"}} = Router.call("DELETE", "users/#{ann.id}", %{}, ann)
    {:ok, %{code: code}} = AccountDeletion.start(ann)
    wrong = if code == "000000", do: "111111", else: "000000"
    assert {:error, 422, %{error: "wrong_code", tries_left: 4}} = Router.call("DELETE", "users/#{ann.id}", %{"code" => wrong}, ann)
    refute Repo.get(User, ann.id).deleted_at

    assert {:ok, %{deleted: true}} = Router.call("DELETE", "users/#{ann.id}", %{"code" => code}, ann)
    gone = Repo.get(User, ann.id)
    assert gone.deleted_at
    # The name stays for shared history; the email, picture and Apple sign-in don't.
    assert gone.email =~ "@deleted.invalid"
    assert gone.avatar_key == nil and gone.apple_sub == nil
  end

  test "only the newest code works, and only for its own account" do
    ann = user!("ann")
    bob = user!("bob")
    {:ok, %{code: old}} = AccountDeletion.start(ann)
    {:ok, %{code: new}} = AccountDeletion.start(ann)
    if old != new, do: assert({:error, {:wrong_code, _}} = AccountDeletion.finish(ann, old))
    assert {:error, :expired} = AccountDeletion.finish(bob, new)
    assert :ok = AccountDeletion.finish(ann, new)
  end

  test "a sign-in code can't delete an account" do
    ann = user!("ann")
    {:ok, %{code: code}} = Wx.SignIn.start(ann.email)
    assert {:error, :expired} = AccountDeletion.finish(ann, code)
    refute Repo.get(User, ann.id).deleted_at
  end

  test "five wrong tries use up the code" do
    ann = user!("ann")
    {:ok, %{code: code}} = AccountDeletion.start(ann)
    wrong = if code == "000000", do: "111111", else: "000000"
    for _ <- 1..5, do: assert({:error, {:wrong_code, _}} = AccountDeletion.finish(ann, wrong))
    assert {:error, :expired} = AccountDeletion.finish(ann, code)
  end

  test "someone else can't ask to delete your account" do
    ann = user!("ann")
    bob = user!("bob")
    assert {:error, 404, _} = Router.call("POST", "users/#{ann.id}/deletion_code", %{}, bob)
    assert {:error, 404, _} = Router.call("DELETE", "users/#{ann.id}", %{"code" => "123456"}, bob)
  end
end
