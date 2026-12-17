defmodule WxWeb.StopSharingAndCodesTest do
  @moduledoc "Stop Sharing on the web (lists and shared folders), and the sign-in code route the apps and the web share."
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.Api.Router
  alias Wx.Repo

  defp sign_in(conn, user) do
    conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(user, "Web"))
  end

  defp api!(user, method, path, params) do
    {:ok, body} = Router.call(method, path, params, user)
    body
  end

  test "an owner stops sharing a list: everyone else leaves and the invite link turns off", %{conn: conn} do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    m = share!(ann, list, bob)
    # Bob's agent goes with him; then it's already gone, which is no error.
    {:ok, agent} = Wx.Agents.create_identity(bob, "Helper", nil)
    am = api!(bob, "POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => agent.id}).object
    api!(ann, "POST", "invite_links", %{"list_id" => list.id, "role" => "editor"})

    # Bob isn't the owner: no button.
    {:ok, bobs, _} = live(sign_in(build_conn(), bob), "/app/lists/#{list.id}")
    render_click(bobs, "open_sharing", %{})
    refute has_element?(bobs, "#stop-sharing")

    {:ok, view, _} = live(sign_in(conn, ann), "/app/lists/#{list.id}")
    render_click(view, "open_sharing", %{})
    view |> element("#stop-sharing") |> render_click()

    assert Repo.get!(Wx.ListMembership, m.id).deleted_at
    assert Repo.get!(Wx.ListMembership, am.id).deleted_at
    refute render(view) =~ "That&#39;s gone."
    assert {:ok, nil} = Wx.InviteLinks.get(ann, %{"list_id" => list.id})
    assert is_nil(Repo.get!(Wx.List, list.id).deleted_at)
    # Nobody else and no link: nothing left to stop.
    refute has_element?(view, "#stop-sharing")
  end

  test "an owner stops sharing a shared folder", %{conn: conn} do
    ann = user!("ann")
    bob = user!("bob")
    id = Wx.UUIDv7.generate()
    api!(ann, "POST", "shared_folders", %{"id" => id, "title" => "Team", "membership_id" => Wx.UUIDv7.generate()})
    fm = Wx.UUIDv7.generate()
    api!(ann, "POST", "folder_memberships", %{"id" => fm, "shared_folder_id" => id, "email" => bob.email, "role" => "editor"})
    api!(bob, "PUT", "folder_memberships/#{fm}", %{"revision" => Repo.get!(Wx.FolderMembership, fm).revision, "status" => "accepted"})

    {:ok, bobs, _} = live(sign_in(build_conn(), bob), "/app")
    render_click(bobs, "open_folder_sharing", %{"id" => id})
    refute has_element?(bobs, "#stop-sharing-folder")

    {:ok, view, _} = live(sign_in(conn, ann), "/app")
    render_click(view, "open_folder_sharing", %{"id" => id})
    view |> element("#stop-sharing-folder") |> render_click()

    assert Repo.get!(Wx.FolderMembership, fm).deleted_at
    assert is_nil(Repo.get!(Wx.SharedFolder, id).deleted_at)
    assert view |> element("#folder-members") |> render() =~ "Owner"
    assert render(view) =~ "Only You"
    refute has_element?(view, "#stop-sharing-folder")
  end

  test "a code to sign in on another device: yours only, and it signs you in once" do
    ann = user!("ann")
    bob = user!("bob")

    assert {:ok, %{code: code, email: email}} = Router.call("POST", "users/#{ann.id}/sign_in_code", %{}, ann)
    assert email == ann.email
    assert code =~ ~r/^\d{6}$/
    # Someone else's id isn't a route.
    assert {:error, 404, _} = Router.call("POST", "users/#{ann.id}/sign_in_code", %{}, bob)

    assert {:ok, %{user: %{id: id}}} = Wx.SignIn.finish(ann.email, code, device: "Phone")
    assert id == ann.id
    assert {:error, _} = Wx.SignIn.finish(ann.email, code, device: "Phone")
  end

  test "settings on the web shows the code from the same route", %{conn: conn} do
    ann = user!("ann")
    {:ok, view, _} = live(sign_in(conn, ann), "/app/settings/account")
    view |> element("#add-device") |> render_click()
    assert view |> element("#device-code-value") |> render() =~ ~r/\d{6}/
  end
end
