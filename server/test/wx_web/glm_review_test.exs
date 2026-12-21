defmodule WxWeb.GlmReviewTest do
  @moduledoc "What the outside review of Dec 21 found (GLM), each proven fixed."
  # Not async: turns link previews on for this server.
  use WxWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.Api.Router

  defp sign_in(conn, user), do: conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(user, "Web"))
  defp id, do: Wx.UUIDv7.generate()

  test "the web reads a link's page only when the link was added: a viewer can't make the server fetch addresses", %{conn: conn} do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob, "viewer")
    task = task!(ann, list, "Tickets")
    Application.put_env(:wxnderlist, :link_preview_fetch, true)
    on_exit(fn -> Application.put_env(:wxnderlist, :link_preview_fetch, false) end)

    {:error, {:live_redirect, %{to: to}}} = live(sign_in(conn, bob), "/app/tasks/#{task.id}")
    {:ok, view, _} = live(sign_in(conn, bob), to)
    url = "http://127.0.0.1:9/#{id()}"
    render_hook(view, "add_link", %{"url" => url})

    refute Wx.Repo.exists?(Wx.Link)
    # Asked for, it would be being read or already remembered.
    assert :ets.lookup(:wx_link_previews_reading, url) == [] and Wx.LinkPreview.cached(url) == nil
  end

  test "accepting a shared folder counts toward the folders a person has", _ do
    ann = user!("ann")
    bob = user!("bob")
    folder = fn t -> elem(Router.call("POST", "shared_folders", %{"id" => id(), "title" => t}, ann), 1).object end
    {:ok, %{object: m}} = Router.call("POST", "folder_memberships", %{"id" => id(), "shared_folder_id" => folder.("One").id, "email" => bob.email}, ann)
    assert {:ok, _} = Router.call("POST", "private_folders", %{"id" => id(), "title" => "Mine"}, bob)

    Application.put_env(:wxnderlist, :limits, %{folders_per_person: 1})
    on_exit(fn -> Application.delete_env(:wxnderlist, :limits) end)
    assert {:error, 422, _} = Router.call("PUT", "folder_memberships/#{m.id}", %{"revision" => m.revision, "status" => "accepted"}, bob)
  end

  test "a file's name and type have a limit", _ do
    ann = user!("ann")
    task = task!(ann, list!(ann, "Trip"), "Tickets")
    file = &Router.call("POST", "files", Map.merge(%{"id" => id(), "task_id" => task.id, "name" => "a.pdf", "content_type" => "application/pdf", "byte_size" => 10}, &1), ann)
    assert {:ok, _} = file.(%{})
    assert {:error, 422, _} = file.(%{"name" => String.duplicate("a", 1001)})
    assert {:error, 422, _} = file.(%{"content_type" => String.duplicate("a", 256)})
  end
end
