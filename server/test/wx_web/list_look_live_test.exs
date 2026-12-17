defmodule WxWeb.ListLookLiveTest do
  @moduledoc "The web's icon and colour picker for a list or folder (the iPhone's twin: ListIconsTests)."
  use WxWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.Repo

  setup %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Trips")
    conn = conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(ann, "Web"))
    {:ok, conn: conn, ann: ann, list: list}
  end

  test "pick an icon by a German word with a typo, a colour, and Done saves both; the sidebar draws them", %{conn: conn, list: list} do
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    refute has_element?(view, "#look-picker")
    view |> element("#list-look") |> render_click()
    assert has_element?(view, "#look-picker", "Icon and color")
    render_change(view, "look_query", %{"q" => "flugzug"})
    assert has_element?(view, "#look-picker button[phx-value-name=plane]")
    render_click(view, "look_icon", %{"name" => "plane"})
    render_click(view, "look_color", %{"key" => "blue"})
    # Nothing is written until Done.
    assert is_nil(Repo.get!(Wx.List, list.id).icon)
    render_click(view, "look_save", %{})
    saved = Repo.get!(Wx.List, list.id)
    assert {saved.icon, saved.color} == {"plane", "blue"}
    refute has_element?(view, "#look-picker")
    assert has_element?(view, "#nav-#{list.id} svg.wx-list-icon")
  end

  test "Cancel drops the choice; Remove and Done take the look away", %{conn: conn, list: list} do
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    view |> element("#list-look") |> render_click()
    render_click(view, "look_icon", %{"name" => "house"})
    render_click(view, "look_cancel", %{})
    assert is_nil(Repo.get!(Wx.List, list.id).icon)
    view |> element("#list-look") |> render_click()
    render_click(view, "look_icon", %{"name" => "house"})
    render_click(view, "look_color", %{"key" => "teal"})
    render_click(view, "look_save", %{})
    view |> element("#list-look") |> render_click()
    render_click(view, "look_clear", %{})
    render_click(view, "look_save", %{})
    saved = Repo.get!(Wx.List, list.id)
    assert {saved.icon, saved.color} == {nil, nil}
  end

  test "a choice that isn't offered changes nothing; a nonsense query finds nothing", %{conn: conn, list: list} do
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    view |> element("#list-look") |> render_click()
    render_click(view, "look_icon", %{"name" => "not-an-icon"})
    render_click(view, "look_color", %{"key" => "#ff0000"})
    render_click(view, "look_save", %{})
    saved = Repo.get!(Wx.List, list.id)
    assert {saved.icon, saved.color} == {nil, nil}
    view |> element("#list-look") |> render_click()
    assert render_change(view, "look_query", %{"q" => "xqzv"}) =~ "No icons found"
  end

  test "a folder's menu opens the picker for the folder", %{conn: conn, ann: ann, list: list} do
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    render_submit(view, "new_folder", %{"title" => "Holidays"})
    folder = Repo.get_by!(Wx.PrivateFolder, user_id: ann.id, title: "Holidays")
    render_click(view, "open_look", %{"kind" => "private", "id" => folder.id, "title" => "Holidays", "icon" => "", "color" => ""})
    render_click(view, "look_icon", %{"name" => "ship"})
    render_click(view, "look_save", %{})
    assert Repo.get!(Wx.PrivateFolder, folder.id).icon == "ship"
    assert has_element?(view, "#folder-#{folder.id} svg.wx-folder-icon")
  end
end
