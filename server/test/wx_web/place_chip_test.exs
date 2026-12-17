defmodule WxWeb.PlaceChipTest do
  @moduledoc "My reminder at a place shows on the to-do in the web, and can be changed or taken off there."
  use WxWeb.ConnCase, async: true
  import Phoenix.LiveViewTest
  import Wx.SyncHelpers

  defp sign_in(conn, user), do: conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(user, "Web"))

  defp place!(user, task) do
    {:ok, %{value: r}} =
      Wx.UserItems.create(user, :reminder, %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "mode" => "place", "latitude" => 47.3769,
        "longitude" => 8.5417, "radius" => 150, "place_name" => "Migros", "place_trigger" => "arrive"})
    r
  end

  test "the chip shows the place; trigger and circle change; remove takes it off", %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Einkauf")
    task = task!(ann, list, "Milch")
    r = place!(ann, task)
    {:ok, view, _} = live(sign_in(conn, ann), "/app/lists/#{list.id}?task=#{task.id}")
    assert has_element?(view, "#where-chip", "Migros")

    view |> element("#where-menu button", "When I leave") |> render_click()
    view |> element("#where-menu button", "Within 500 m") |> render_click()
    assert %{place_trigger: "leave", radius: 500} = Wx.Repo.get!(Wx.Reminder, r.id)

    view |> element("#where-menu button", "Remove") |> render_click()
    assert Wx.Repo.get!(Wx.Reminder, r.id).deleted_at
    refute has_element?(view, "#where-chip")
  end

  test "no chip without a place", %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Einkauf")
    task = task!(ann, list, "Brot")
    {:ok, view, _} = live(sign_in(conn, ann), "/app/lists/#{list.id}?task=#{task.id}")
    refute has_element?(view, "#where-chip")
  end
end
