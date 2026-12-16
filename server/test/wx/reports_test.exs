defmodule Wx.ReportsTest do
  @moduledoc "Reporting an invitation, a comment or a person (Wx.Reports): an email to support."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  import Swoosh.TestAssertions
  alias Wx.{Repo, UUIDv7}
  alias Wx.Api.Router

  defp report(user, params), do: Router.request("POST", "reports", params, user)

  test "reporting an invitation emails support who, what and when, with the note" do
    ann = user!("ann")
    bob = user!("bob")
    {:ok, %{object: m}} = Router.call("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => list!(ann, "Free Money").id, "email" => bob.email}, ann)

    assert {:ok, %{reported: true, sent: true, block: nil}} = report(bob, %{"kind" => "invitation", "list_membership_id" => m.id, "note" => "  Spam, I don't know them. "})

    assert_email_sent(fn email ->
      assert email.to == [{"", "support@wxnderlist.test"}]
      assert email.reply_to == {"bob", bob.email}
      assert email.subject == "Report: an invitation from ann"
      assert email.text_body =~ "An invitation to the list “Free Money” was reported."
      assert email.text_body =~ "Reported: ann <#{ann.email}> (person, id #{ann.id})"
      assert email.text_body =~ "Reported by: bob <#{bob.email}> (person, id #{bob.id})"
      assert email.text_body =~ "Sent: #{m.id |> UUIDv7.timestamp() |> DateTime.to_iso8601()}"
      assert email.text_body =~ "Reported at: "
      assert email.text_body =~ "Their note: \nSpam, I don't know them."
    end)

    # The invitation stays (reporting isn't declining).
    assert Repo.get(Wx.ListMembership, m.id).deleted_at == nil
  end

  test "a folder invitation names the folder; reporting with block also blocks and declines" do
    ann = user!("ann")
    bob = user!("bob")
    {:ok, %{object: folder}} = Router.call("POST", "shared_folders", %{"id" => UUIDv7.generate(), "title" => "Family"}, ann)
    {:ok, %{object: m}} = Router.call("POST", "folder_memberships", %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => bob.email}, ann)
    block_id = UUIDv7.generate()

    assert {:ok, %{reported: true, block: %{type: "block", id: ^block_id, blocked_user_id: blocked}}} =
             report(bob, %{"kind" => "invitation", "folder_membership_id" => m.id, "block" => true, "block_id" => block_id})

    assert blocked == ann.id
    assert_email_sent(fn email -> assert email.text_body =~ "An invitation to the folder “Family” was reported." end)
    assert Repo.get(Wx.FolderMembership, m.id).deleted_at
    assert Wx.Blocks.blocks?(bob.id, ann.id)
  end

  test "a comment's text goes with it; only comments you can read" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(ann, list, "Tickets")
    {:ok, %{object: c}} = Router.call("POST", "comments", %{"id" => UUIDv7.generate(), "task_id" => task.id, "text" => "something nasty"}, ann)

    assert {:ok, %{sent: true}} = report(bob, %{"kind" => "comment", "comment_id" => c.id})

    assert_email_sent(fn email ->
      assert email.subject == "Report: a comment by ann"
      assert email.text_body =~ "A comment on “Tickets” in the list “Trip” was reported."
      assert email.text_body =~ "The comment:\nsomething nasty"
      assert email.text_body =~ "Their note: (none)"
    end)

    assert {:error, 404, _} = report(user!("cat"), %{"kind" => "comment", "comment_id" => c.id})
    refute_email_sent()
  end

  test "a person you share with, or have blocked; never yourself, a stranger, or someone else's invitation" do
    ann = user!("ann")
    bob = user!("bob")
    cat = user!("cat")
    list = list!(ann, "Trip")
    share!(ann, list, bob)

    assert {:ok, %{sent: true}} = report(bob, %{"kind" => "person", "user_id" => ann.id, "note" => "rude"})
    assert_email_sent(fn email -> assert email.subject == "Report: ann" and email.text_body =~ "A person was reported." end)

    assert {:error, 404, _} = report(bob, %{"kind" => "person", "user_id" => cat.id})
    {:ok, _} = Router.call("POST", "blocks", %{"id" => UUIDv7.generate(), "blocked_user_id" => cat.id}, bob)
    assert {:ok, %{sent: true}} = report(bob, %{"kind" => "person", "user_id" => cat.id})

    assert {:error, 422, %{message: "You can't report yourself."}} = report(bob, %{"kind" => "person", "user_id" => bob.id})
    {:ok, %{object: m}} = Router.call("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => list!(ann).id, "email" => cat.email}, ann)
    assert {:error, 404, _} = report(bob, %{"kind" => "invitation", "list_membership_id" => m.id})
    assert {:error, 422, _} = report(bob, %{"kind" => "spam"})
    assert {:error, 422, %{message: "That note is too long" <> _}} =
             report(bob, %{"kind" => "person", "user_id" => ann.id, "note" => String.duplicate("x", Wx.Limits.get(:report_note_length) + 1)})
  end

  test "too many reports at once are refused (rate limit `report`)" do
    ann = user!("ann")
    bob = user!("bob")
    share!(ann, list!(ann), bob)
    :ok = Wx.Rates.check(:report, [person: bob.id], amount: Wx.Rates.all().report.person.max)

    assert {:error, 429, %{error: "rate_limited", message: "Too many reports at once. Try again " <> _}} =
             report(bob, %{"kind" => "person", "user_id" => ann.id})

    refute_email_sent()
  end
end

defmodule Wx.ReportsNoSupportTest do
  use Wx.DataCase, async: false

  import Wx.SyncHelpers
  import Swoosh.TestAssertions
  import ExUnit.CaptureLog

  test "without SUPPORT_EMAIL a report is only logged, by kind and ids, never its words" do
    address = Application.get_env(:wxnderlist, :support_email)
    Application.delete_env(:wxnderlist, :support_email)
    on_exit(fn -> Application.put_env(:wxnderlist, :support_email, address) end)
    ann = user!("ann")
    bob = user!("bob")
    share!(ann, list!(ann), bob)

    log = capture_log(fn -> assert {:ok, %{sent: false}} = Wx.Api.Router.call("POST", "reports", %{"kind" => "person", "user_id" => ann.id, "note" => "secret words"}, bob) end)

    assert log =~ "report (no SUPPORT_EMAIL, so not emailed): person of #{ann.id} by #{bob.id}"
    refute log =~ "secret words"
    refute_email_sent()
  end
end
