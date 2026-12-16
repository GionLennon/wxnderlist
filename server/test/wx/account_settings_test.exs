defmodule Wx.AccountSettingsTest do
  @moduledoc "Notification choices and start-week-on."
  use Wx.DataCase, async: false
  use Oban.Testing, repo: Wx.Repo

  import Wx.SyncHelpers
  alias Wx.Api.Router

  defp set!(user, key, value), do: {:ok, _} = Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => key, "value" => value}, user)

  test "the new settings accept their values and nothing else" do
    ann = user!("ann")
    for {k, v} <- [{"notify_reminders", "false"}, {"notify_comments", "false"}, {"notify_activity", "true"},
                   {"start_week", "sunday"}] do
      assert {:ok, _} = Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => k, "value" => v}, ann), "#{k}=#{v}"
    end

    for {k, v} <- [{"start_week", "friday"}, {"daily_summary", "true"}, {"time_zone", "+01:00"}] do
      assert {:error, _, _} = Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => k, "value" => v}, ann), "#{k}=#{v}"
    end
  end

  test "each kind of email can be turned off on its own" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    task = task!(ann, list, "Tickets")
    share!(ann, list, bob)

    # Comments: on by default; off stops them.
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "hi"}, bob)
    assert_enqueued(worker: Wx.Notify.EmailJob, args: %{kind: "comment", to: ann.id})
    set!(ann, "notify_comments", "false")
    Oban.Testing.with_testing_mode(:manual, fn -> :ok end)
    before = length(all_enqueued(worker: Wx.Notify.EmailJob))
    {:ok, _} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "again"}, bob)
    assert length(all_enqueued(worker: Wx.Notify.EmailJob)) == before

    # Invitations are activity in shared lists.
    cat = user!("cat")
    set!(cat, "notify_activity", "false")
    other = list!(ann, "Other")
    {:ok, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => other.id, "email" => cat.email}, ann)
    refute_enqueued(worker: Wx.Notify.EmailJob, args: %{kind: "invited_list"})
  end
end
