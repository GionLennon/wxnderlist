defmodule Wx.NotifyTest do
  use Wx.DataCase, async: false

  use Oban.Testing, repo: Wx.Repo
  import Swoosh.TestAssertions
  import Wx.SyncHelpers
  alias Wx.Api.Router

  defp perform_emails do
    for job <- all_enqueued(worker: Wx.Notify.EmailJob) do
      :ok = perform_job(Wx.Notify.EmailJob, job.args)
      Wx.Repo.delete!(job)
    end
  end

  test "an invitation is emailed to the invitee" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Groceries")

    {:ok, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "email" => bob.email, "role" => "editor"}, ann)
    perform_emails()
    assert_email_sent(subject: "ann invited you to “Groceries”")
  end

  test "comments and assignments email the other person only when they're offline and opted in" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(bob, list, "Pack")

    # Bob is offline: Ann's comment on his to-do emails him.
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "socks?"}, ann)
    perform_emails()
    assert_email_sent(subject: "ann commented on “Pack”")

    # Assigning Bob emails him too.
    t = reload(task)
    {:ok, _} = Router.call("PUT", "tasks/#{t.id}", %{"revision" => t.revision, "assignee_id" => bob.id}, ann)
    perform_emails()
    assert_email_sent(subject: "ann assigned you “Pack”")

    # Bob turns emails off: nothing more.
    {:ok, _} = Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => "email_notifications", "value" => "false"}, bob)
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "again"}, ann)
    perform_emails()
    refute_email_sent()
  end

  test "someone invited but not yet in the list gets no emails about it, not even @mentions or assignments" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    task = task!(ann, list, "Pack")
    {:ok, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "email" => bob.email, "role" => "editor"}, ann)
    perform_emails()
    assert_email_sent(subject: "ann invited you to “Trip”")

    # Bob can read the list now (it's downloaded, hidden), but he hasn't joined.
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "@bob socks?"}, ann)
    t = reload(task)
    # Not someone to assign to yet either.
    assert {:error, 422, _} = Router.call("PUT", "tasks/#{t.id}", %{"revision" => t.revision, "assignee_id" => bob.id}, ann)
    assert reload(task).assignee_id == nil
    perform_emails()
    refute_email_sent()
  end

  test "an @mention emails the person mentioned, once, even on someone else's to-do" do
    ann = user!("ann")
    bob = user!("bob")
    cat = user!("cat")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    share!(ann, list, cat)
    task = task!(ann, list, "Pack")

    # Cat isn't on the to-do at all; @cat tells her. Bob, not mentioned, hears nothing.
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "@cat, socks?"}, ann)
    perform_emails()
    assert_email_sent(subject: "ann mentioned you on “Pack”", to: [{"cat", cat.email}])
    refute_email_sent()

    # Bob made this one and is mentioned: one email, "mentioned you", not two.
    mine = task!(bob, list, "Tickets")
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => mine.id, "text" => "@bob done?"}, ann)
    perform_emails()
    assert_email_sent(subject: "ann mentioned you on “Tickets”")
    refute_email_sent()

    # Someone who isn't a member can't be mentioned.
    dan = user!("dan")
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "@dan?"}, ann)
    perform_emails()
    refute_email_sent()
    assert dan
  end

  test "the web's Activity shows a comment that mentions you as \"mentioned you\"" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(ann, list, "Pack")
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "socks?"}, ann)
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "@bob tent?"}, ann)

    kinds = for item <- Wx.Web.activity(bob), item.kind in [:commented, :mentioned], do: {item.kind, item.text}
    assert kinds == [{:mentioned, "@bob tent?"}, {:commented, "socks?"}]
  end

  test "nobody is emailed about their own actions, or while connected" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(bob, list, "Pack")

    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "mine"}, bob)

    :pg.join(Wx.Online, bob.id, self())
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "while online"}, ann)
    perform_emails()
    refute_email_sent()
  end

  test "reminders are emailed at delivery when no device is connected" do
    ann = user!("ann")
    task = task!(ann, list!(ann, "Chores"), "Water plants")
    {:ok, %{value: r}} = Wx.UserItems.create(ann, :reminder, %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "remind_at" => DateTime.to_iso8601(DateTime.utc_now())})
    {:delivered, _} = Wx.Reminders.deliver(r.id, DateTime.to_iso8601(r.remind_at))
    perform_emails()
    assert_email_sent(subject: "Reminder: Water plants")
  end
end
