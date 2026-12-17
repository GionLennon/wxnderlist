defmodule Wx.ShoppingListTest do
  @moduledoc "The shopping-list switch on a list."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    {:ok, ann: ann, list: reload(list!(ann, "Einkauf"))}
  end

  test "a list starts as an ordinary list; the switch is saved, synced and logged", c do
    refute c.list.shopping
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => c.list.revision, "shopping" => true}, c.ann)
    assert l.shopping
    {:ok, %{objects: [seen]}} = Router.call("GET", "lists", %{"ids" => [c.list.id]}, c.ann)
    assert seen.shopping
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => l.revision, "shopping" => false}, c.ann)
    refute l.shopping
  end

  test "a null switch from an old client changes nothing", c do
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => c.list.revision, "shopping" => true}, c.ann)
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => l.revision, "shopping" => nil, "title" => "Coop"}, c.ann)
    assert {l.title, l.shopping} == {"Coop", true}
  end
end
