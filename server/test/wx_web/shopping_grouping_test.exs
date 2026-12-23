defmodule WxWeb.ShoppingGroupingTest do
  @moduledoc "A shopping list groups by aisle until something else is picked; both picks are saved. And a weekday repeat in German."
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.Repo

  test "by aisle on its own, another pick is kept, and aisle can be picked again", %{conn: conn} do
    ann = user!("ann")
    list = ann |> list!("Groceries") |> Ecto.Changeset.change(shopping: true) |> Repo.update!()
    {:ok, _} = Wx.Api.Router.call("POST", "tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => "Milk"}, ann)
    conn = conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(ann, "Web"))

    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    assert has_element?(view, "section[data-section^='aisle:']")

    render_click(view, "group", %{"by" => "none"})
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    refute has_element?(view, "section[data-section]")

    render_click(view, "group", %{"by" => "aisle"})
    assert Wx.Web.chosen_grouping(ann, {:list, list.id}) == "aisle"
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    assert has_element?(view, "section[data-section^='aisle:']")
  end

  test "a repeat on weekdays reads in German" do
    Gettext.with_locale(WxWeb.Gettext, "de", fn ->
      assert Wx.When.repeat_label("week", 1, [4, 1]) == "Jede Woche am Mo, Do"
      assert Wx.When.repeat_label("week", 2, [1]) == "Alle 2 Wochen am Mo"
    end)
  end
end
