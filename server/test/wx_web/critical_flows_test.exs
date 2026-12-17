defmodule WxWeb.CriticalFlowsTest do
  @moduledoc """
  The flows that always have to work, driven through the page as a person does: make a list, add
  to-dos, share it (with someone who has an account, with an address that has none, and by a link),
  and the people it's shared with get in and see the to-dos. bin/mac-check and bin/ios-check have
  the same flows for the apps (`critical_flows`).
  """
  use WxWeb.ConnCase, async: false
  use Oban.Testing, repo: Wx.Repo

  import Phoenix.LiveViewTest
  import Ecto.Query
  import Wx.SyncHelpers
  alias Wx.Repo

  defp sign_in(conn, user) do
    token = Wx.Accounts.issue_token(user, "Web")

    conn
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.put_session(:token, token)
    |> Plug.Conn.put_session(:live_socket_id, "token_socket:" <> WxWeb.UserSocket.token_id(token))
  end

  # Ann makes "Groceries" from the sidebar's New List and adds two to-dos in it: the list's path.
  defp groceries!(conn) do
    {:ok, view, _} = live(conn, "/app")
    view |> element("#new-list-form") |> render_submit(%{"title" => "Groceries"})
    path = assert_patch(view)
    for title <- ["Milk", "Eggs"], do: view |> element("#add-form") |> render_submit(%{"title" => title})
    html = render(view)
    assert html =~ "Milk" and html =~ "Eggs"
    {view, path}
  end

  defp open_share(view) do
    view |> element("button.wx-share", "Share") |> render_click()
  end

  defp invite(view, email) do
    open_share(view)
    view |> element("#invite-people-list") |> render_click()
    view |> element("#invite-people") |> render_submit(%{"emails" => email, "role" => "editor"})
  end

  defp sees_groceries(conn, user, path) do
    {:ok, _view, html} = live(sign_in(conn, user), path)
    assert html =~ "Groceries" and html =~ "Milk" and html =~ "Eggs"
  end

  setup %{conn: conn} do
    ann = user!("ann")
    %{ann: ann, conn: sign_in(conn, ann)}
  end

  test "share with someone who has an account: they accept, and see the list's to-dos", %{conn: conn} do
    bob = user!("bob")
    {view, path} = groceries!(conn)
    invite(view, bob.email)
    refute has_element?(view, "#invite-problems")

    {:ok, bobs, _} = live(sign_in(build_conn(), bob), path)
    bobs |> element(~s(button[phx-click="accept"][phx-value-kind="list"])) |> render_click()
    "/app/lists/" <> list_id = path
    assert [%{status: "accepted", role: "editor"}] = Repo.all(from m in Wx.ListMembership, where: m.user_id == ^bob.id and m.list_id == ^list_id)
    sees_groceries(build_conn(), bob, path)
  end

  test "share with an address that has no account: they're emailed a link, sign in, join, and see the list", %{conn: conn} do
    {view, path} = groceries!(conn)
    html = invite(view, "dee@example.com")
    assert html =~ "Emailed an invitation to dee@example.com."

    [job] = all_enqueued(worker: Wx.Notify.EmailJob)
    email = Wx.Notify.build(job.args)
    assert email.to == [{"", "dee@example.com"}]
    [_, token] = Regex.run(~r{/join/([A-Za-z0-9_-]+)}, email.text_body)

    # Signed out, the link asks once, then makes their account (no address to type again), signs
    # in and joins; after their name, they land in the list.
    out = get(build_conn(), "/join/#{token}")
    assert html_response(out, 200) =~ "dee@example.com"
    joined = out |> recycle() |> post("/join/#{token}")
    assert redirected_to(joined) == "/welcome" and get_session(joined, :after_name) == path
    dee = Wx.Repo.get_by!(Wx.User, email: "dee@example.com")
    sees_groceries(build_conn(), dee, path)
  end

  test "share by a link: Make link, and whoever opens it joins and sees the list", %{conn: conn} do
    {view, path} = groceries!(conn)
    open_share(view)
    "/app/lists/" <> list_id = path
    html = view |> element("#make-link-#{list_id}") |> render_click()
    [_, token] = Regex.run(~r{/join/([A-Za-z0-9_-]+)}, html)

    cy = user!("cy")
    joined = sign_in(build_conn(), cy) |> post("/join/#{token}")
    assert redirected_to(joined) == path
    sees_groceries(build_conn(), cy, path)
  end
end
