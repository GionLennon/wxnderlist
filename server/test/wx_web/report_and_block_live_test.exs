defmodule WxWeb.ReportAndBlockLiveTest do
  @moduledoc "Report or block on the web (WxWeb.Reporting): from an invitation, a person, a comment; Settings lists who's blocked."
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  import Swoosh.TestAssertions
  alias Wx.{Repo, UUIDv7}
  alias Wx.Api.Router

  defp sign_in(conn, user) do
    token = Wx.Accounts.issue_token(user, "Web")
    conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, token)
  end

  defp invite!(inviter, list, invitee) do
    {:ok, %{object: m}} = Router.call("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => list.id, "email" => invitee.email}, inviter)
    m
  end

  test "from a list invitation: report with a note and block; the invitation goes and so does the list", %{conn: conn} do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Free Money")
    m = invite!(ann, list, bob)

    {:ok, view, _} = live(sign_in(conn, bob), "/app/lists/#{list.id}")
    view |> element("#report-invitation") |> render_click()
    assert has_element?(view, "#report", "Report this invitation from ann")
    # Blocking is ticked for an invitation.
    assert has_element?(view, "#report-block[checked]")

    view |> form("#report-form", %{"note" => "spam", "block" => "true"}) |> render_submit()

    assert_email_sent(fn email -> assert email.subject == "Report: an invitation from ann" and email.text_body =~ "spam" end)
    assert Wx.Blocks.blocks?(bob.id, ann.id)
    assert Repo.get!(Wx.ListMembership, m.id).deleted_at
    assert_patch(view, "/app")
    assert has_element?(view, "#report-sent", "Thanks for telling us")
    view |> element("#report-sent button", "Done") |> render_click()
    refute has_element?(view, "#report")
    refute render(view) =~ "Free Money"
  end

  test "from a folder invitation in the sidebar: block without reporting", %{conn: conn} do
    ann = user!("ann")
    bob = user!("bob")
    {:ok, %{object: folder}} = Router.call("POST", "shared_folders", %{"id" => UUIDv7.generate(), "title" => "Family"}, ann)
    {:ok, %{object: m}} = Router.call("POST", "folder_memberships", %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => bob.email}, ann)

    {:ok, view, _} = live(sign_in(conn, bob), "/app")
    view |> element("#report-invite-#{m.id}") |> render_click()
    view |> element("#report-block-only") |> render_click()

    refute has_element?(view, "#report")
    assert Wx.Blocks.blocks?(bob.id, ann.id)
    assert Repo.get!(Wx.FolderMembership, m.id).deleted_at
    refute render(view) =~ "invited you to the folder"
    refute_email_sent()
  end

  test "from a person in the sharing sheet: anyone can report others, never themselves", %{conn: conn} do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob, "viewer")

    {:ok, view, _} = live(sign_in(conn, bob), "/app/lists/#{list.id}")
    html = render_click(view, "open_sharing", %{})
    assert html =~ ~s(phx-value-kind="person" phx-value-id="#{ann.id}")
    refute html =~ ~s(phx-value-kind="person" phx-value-id="#{bob.id}")

    render_click(view, "open_report", %{"kind" => "person", "id" => ann.id})
    assert has_element?(view, "#report", "Report ann")
    refute has_element?(view, "#report-block[checked]")
    view |> form("#report-form", %{"note" => ""}) |> render_submit()
    assert_email_sent(fn email -> assert email.subject == "Report: ann" end)
    refute Wx.Blocks.blocks?(bob.id, ann.id)

    # Yourself: nothing opens.
    render_click(view, "open_report", %{"kind" => "person", "id" => bob.id})
    refute has_element?(view, "#report-form")
  end

  test "from someone else's comment (not your own)", %{conn: conn} do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(ann, list, "Tickets")
    {:ok, %{object: theirs}} = Router.call("POST", "comments", %{"id" => UUIDv7.generate(), "task_id" => task.id, "text" => "nasty words"}, ann)
    {:ok, %{object: mine}} = Router.call("POST", "comments", %{"id" => UUIDv7.generate(), "task_id" => task.id, "text" => "ok"}, bob)

    {:ok, view, _} = live(sign_in(conn, bob), "/app/lists/#{list.id}?task=#{task.id}")
    assert has_element?(view, "#comment-#{theirs.id} .wx-page-menu", "Report Comment…")
    refute has_element?(view, "#comment-#{mine.id} .wx-page-menu", "Report Comment…")

    view |> element("#comment-#{theirs.id} .wx-page-menu button", "Report Comment…") |> render_click()
    assert has_element?(view, "#report", "Report this comment by ann")
    view |> form("#report-form", %{"note" => "please look"}) |> render_submit()
    assert_email_sent(fn email -> assert email.text_body =~ "nasty words" and email.text_body =~ "please look" end)
  end

  test "Settings lists who you've blocked, with Unblock", %{conn: conn} do
    ann = user!("ann")
    bob = user!("bob")
    share!(ann, list!(ann), bob)
    {:ok, view, _} = live(sign_in(conn, bob), "/app/settings/blocked")
    assert has_element?(view, "#blocked-none")

    {:ok, %{object: block}} = Router.call("POST", "blocks", %{"id" => UUIDv7.generate(), "blocked_user_id" => ann.id}, bob)
    {:ok, view, _} = live(sign_in(build_conn(), bob), "/app/settings/blocked")
    assert has_element?(view, "#block-#{block.id}", "ann")
    assert has_element?(view, "#block-#{block.id}", ann.email)

    view |> element("#unblock-#{block.id}") |> render_click()
    refute has_element?(view, "#block-#{block.id}")
    assert has_element?(view, "#blocked-none")
    refute Wx.Blocks.blocks?(bob.id, ann.id)
  end
end
