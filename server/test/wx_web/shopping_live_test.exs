defmodule WxWeb.ShoppingLiveTest do
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ecto.Query, only: [from: 2]
  import Wx.SyncHelpers
  alias Wx.{Repo, Reuse}

  defp sign_in(conn, user) do
    conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(user, "Web"))
  end

  defp count(list, title), do: Repo.all(from t in Wx.Task, where: t.list_id == ^list.id and t.title == ^title and is_nil(t.deleted_at)) |> length()

  setup %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Einkauf")
    {:ok, _} = Wx.Api.Router.call("PUT", "lists/#{list.id}", %{"revision" => reload(list).revision, "shopping" => true}, ann)
    %{conn: sign_in(conn, ann), ann: ann, list: list}
  end

  test "names match ignoring case, accents, spaces and one full stop" do
    assert Reuse.key("  Milch. ") == Reuse.key("MILCH")
    assert Reuse.key("Crème  fraîche") == Reuse.key("creme fraiche")
    refute Reuse.key("Milch") == Reuse.key("Milchreis")
  end

  test "a ticked item comes back instead of being added twice", %{conn: conn, ann: ann, list: list} do
    milk = task!(ann, list, "Milch")
    {:ok, _} = Wx.Api.Router.call("PUT", "tasks/#{milk.id}", %{"revision" => reload(milk).revision, "completed" => true}, ann)
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    view |> form("#add-form", %{"title" => "milch"}) |> render_submit()
    assert count(list, "Milch") == 1
    refute Repo.get!(Wx.Task, milk.id).completed
    assert has_element?(view, "#shop-notice", "back on the list")
  end

  test "an open item is pointed at; Add anyway adds it", %{conn: conn, ann: ann, list: list} do
    task!(ann, list, "Brot")
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    view |> form("#add-form", %{"title" => "Brot"}) |> render_submit()
    assert count(list, "Brot") == 1
    assert has_element?(view, "#shop-notice", "already on the list")
    view |> element("#shop-add-anyway") |> render_click()
    assert count(list, "Brot") == 2
    refute has_element?(view, "#shop-notice")
  end

  test "a list that is not a shopping list adds as before", %{conn: conn, ann: ann} do
    other = list!(ann, "Arbeit")
    task!(ann, other, "Brot")
    {:ok, view, _} = live(conn, "/app/lists/#{other.id}")
    view |> form("#add-form", %{"title" => "Brot"}) |> render_submit()
    assert count(other, "Brot") == 2
  end

  test "the field suggests the ticked names", %{conn: conn, ann: ann, list: list} do
    t = task!(ann, list, "Rüebli")
    {:ok, _} = Wx.Api.Router.call("PUT", "tasks/#{t.id}", %{"revision" => reload(t).revision, "completed" => true}, ann)
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    assert has_element?(view, "#shopping-catalogue option[value=Rüebli]")
  end

  test "the rows are grouped by aisle, and dragging one to another aisle moves it for good", %{conn: conn, ann: ann, list: list} do
    unknown = task!(ann, list, "Dingsbums")
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    assert has_element?(view, "#group-by", "By aisle")
    assert has_element?(view, "section[data-section='aisle:other']", "Dingsbums")

    render_hook(view, "drop_in_group", %{"items" => [%{"id" => unknown.id, "from" => "aisle:other"}], "to" => "aisle:household"})
    assert Repo.get!(Wx.Task, unknown.id).aisle == "household"
    assert has_element?(view, "section[data-section='aisle:household']", "Dingsbums")
  end
end
