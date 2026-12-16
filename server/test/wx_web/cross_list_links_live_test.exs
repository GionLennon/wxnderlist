defmodule WxWeb.CrossListLinksLiveTest do
  @moduledoc """
  Links to items in other lists on the web: the linked item shows with its list
  and opens there; someone who can't open that list sees only that there's a
  link; the other item shows "Linked from … in …" to those who can see where
  the link was made; "Link an item" searches other lists (at once in a list
  that's yours alone, after "Other lists" in a shared one).
  """
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.{Repo, UUIDv7}
  alias Wx.Api.Router

  defp sign_in(conn, user) do
    token = Wx.Accounts.issue_token(user, "Web")
    conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, token)
  end

  defp page(user, path) do
    {:ok, view, html} = live(sign_in(build_conn(), user), path)
    {view, html}
  end

  setup do
    ann = user!("ann")
    bob = user!("bob")
    kitchen = list!(ann, "Kitchen")
    share!(ann, kitchen, bob, "editor")
    recipes = list!(ann, "Recipes")
    grout = task!(ann, kitchen, "Grout")
    secret = task!(ann, recipes, "Grandma's secret sauce")
    {:ok, %{object: link}} = Router.call("POST", "item_links", %{"id" => UUIDv7.generate(), "task_id" => grout.id, "other_task_id" => secret.id}, ann)
    {:ok, ann: ann, bob: bob, kitchen: kitchen, recipes: recipes, grout: grout, secret: secret, link: link}
  end

  test "the linker sees the other item with its list's name, and it opens in its list", c do
    {view, html} = page(c.ann, "/app/lists/#{c.kitchen.id}?task=#{c.grout.id}")
    related = view |> element("#related-#{c.link.id}") |> render()
    assert related =~ "secret sauce" and related =~ "Recipes"
    assert html =~ ~s(href="/app/lists/#{c.recipes.id}?task=#{c.secret.id}")
  end

  test "a member who can't open the other list sees that there's a link, never what it's to", c do
    {view, html} = page(c.bob, "/app/lists/#{c.kitchen.id}?task=#{c.grout.id}")
    assert view |> element("#related-#{c.link.id}") |> render() =~ "An item in a list you can&#39;t see"
    refute html =~ "secret sauce"
    refute html =~ "Recipes"
    refute html =~ c.recipes.id
    # Nor in the MCP answer for the same to-do.
    refute inspect(Wx.MCP.call("task", %{"task" => c.grout.id}, c.bob)) =~ "secret sauce"
  end

  test "the other item shows where it was linked from, to someone who can see that list", c do
    {view, _html} = page(c.ann, "/app/lists/#{c.recipes.id}?task=#{c.secret.id}")
    from = view |> element("#related-#{c.link.id}") |> render()
    assert from =~ "Linked from" and from =~ "Grout" and from =~ "Kitchen"
  end

  test "a link whose other item was deleted says it's no longer available", c do
    {:ok, _} = Router.call("DELETE", "tasks/#{c.secret.id}", %{"revision" => reload(c.secret).revision}, c.ann)
    {view, html} = page(c.ann, "/app/lists/#{c.kitchen.id}?task=#{c.grout.id}")
    assert view |> element("#related-#{c.link.id}") |> render() =~ "no longer available"
    refute html =~ "secret sauce"
    # Bob never could see it: to him it's still just a link to a list he can't see.
    {view, _} = page(c.bob, "/app/lists/#{c.kitchen.id}?task=#{c.grout.id}")
    assert view |> element("#related-#{c.link.id}") |> render() =~ "you can&#39;t see"
  end

  test "losing access to the other list: the link shows as unavailable", c do
    carol = user!("carol")
    carols = list!(carol, "Carol's")
    m = share!(carol, carols, c.ann, "viewer")
    tile = task!(carol, carols, "Tile samples")
    {:ok, %{object: l}} = Router.call("POST", "item_links", %{"id" => UUIDv7.generate(), "task_id" => c.grout.id, "other_task_id" => tile.id}, c.ann)
    {:ok, _} = Router.call("DELETE", "list_memberships/#{m.id}", %{"revision" => reload(m).revision}, carol)

    {view, html} = page(c.ann, "/app/lists/#{c.kitchen.id}?task=#{c.grout.id}")
    assert view |> element("#related-#{l.id}") |> render() =~ "you can&#39;t see"
    refute html =~ "Tile samples"
  end

  test "same-list links show both ways, as before", c do
    plan = task!(c.ann, c.kitchen, "Floor plan")
    {:ok, %{object: l}} = Router.call("POST", "item_links", %{"id" => UUIDv7.generate(), "task_id" => c.grout.id, "other_task_id" => plan.id}, c.bob)
    {view, _} = page(c.ann, "/app/lists/#{c.kitchen.id}?task=#{plan.id}")
    row = view |> element("#related-#{l.id}") |> render()
    assert row =~ "Grout" and row =~ "Unlink" and not (row =~ "Linked from")
  end

  test "Link an item: a private list searches every list; a shared one asks first, and says what others will see", c do
    _pesto = task!(c.ann, c.recipes, "Pesto")
    _tiles = task!(c.ann, c.kitchen, "Tiles")

    # Recipes is ann's alone: Kitchen's items are there too, with their list.
    {_view, html} = page(c.ann, "/app/lists/#{c.recipes.id}?task=#{c.secret.id}")
    assert html =~ "Pesto" and html =~ "Tiles · Kitchen"
    refute html =~ "id=\"link-other-lists\""

    # Kitchen is shared: only Kitchen's items until "Other lists".
    {view, html} = page(c.ann, "/app/lists/#{c.kitchen.id}?task=#{c.grout.id}")
    assert html =~ "Tiles"
    refute html =~ "Pesto"
    assert html =~ "People in this list who can&#39;t see the other list will see that there&#39;s a link, not what it&#39;s to."
    html = view |> element("#link-other-lists button") |> render_click()
    assert html =~ "Pesto · Recipes"

    # Picking one links it.
    pesto = Repo.get_by!(Wx.Task, title: "Pesto")
    view |> form("#link-item-#{c.grout.id}-0") |> render_change(%{"other" => pesto.id})
    assert Repo.get_by(Wx.ItemLink, task_id: c.grout.id, other_task_id: pesto.id)
  end
end
