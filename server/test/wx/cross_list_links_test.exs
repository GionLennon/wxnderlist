defmodule Wx.CrossListLinksTest do
  @moduledoc """
  Item links to items in other lists: the link belongs to its own item's list
  (synced and bumped with it, as ever); the server takes one whose other item
  is in another list only if the person making it can open that list then.
  Only ids are kept: nobody without the other list sees its item's title.
  """
  use Wx.DataCase, async: true

  import Ecto.Query
  import Wx.SyncHelpers
  alias Wx.{Repo, UUIDv7}
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    bob = user!("bob")
    carol = user!("carol")
    # Kitchen: ann's, shared with bob. Recipes: ann's alone.
    kitchen = list!(ann, "Kitchen")
    share!(ann, kitchen, bob, "editor")
    recipes = list!(ann, "Recipes")
    {:ok, ann: ann, bob: bob, carol: carol, kitchen: reload(kitchen), recipes: reload(recipes)}
  end

  defp link(user, from, to), do: Router.call("POST", "item_links", %{"id" => UUIDv7.generate(), "task_id" => from.id, "other_task_id" => to.id}, user)

  test "a link to an item in another list you can open: it lives in its own item's list and bumps only that list", c do
    grout = task!(c.ann, c.kitchen, "Grout")
    secret = task!(c.ann, c.recipes, "Grandma's secret sauce")
    recipes_before = reload(c.recipes).revision
    kitchen_before = reload(c.kitchen).revision

    {:ok, %{object: l}} = link(c.ann, grout, secret)
    assert {l.task_id, l.other_task_id, l.list_id, l.other_list_id} == {grout.id, secret.id, c.kitchen.id, c.recipes.id}
    assert reload(c.kitchen).revision > kitchen_before
    assert reload(c.recipes).revision == recipes_before

    # It syncs with Kitchen (bob walks it there), never with Recipes.
    {:ok, %{revisions: [%{id: id}]}} = Router.call("GET", "item_links/revisions", %{"list_id" => c.kitchen.id}, c.bob)
    assert id == l.id
    {:ok, %{revisions: []}} = Router.call("GET", "item_links/revisions", %{"list_id" => c.recipes.id}, c.ann)
  end

  test "the other list can be your Inbox, or a list you open through a shared folder", c do
    grout = task!(c.ann, c.kitchen, "Grout")
    inbox_item = task!(c.ann, inbox!(c.ann), "Call the tiler")
    assert {:ok, _} = link(c.ann, grout, inbox_item)

    {:ok, %{object: folder}} = Router.call("POST", "shared_folders", %{"id" => UUIDv7.generate(), "title" => "Home", "membership_id" => UUIDv7.generate()}, c.carol)
    {:ok, %{object: in_folder}} = Router.call("POST", "lists", %{"id" => UUIDv7.generate(), "title" => "Garden", "shared_folder_id" => folder.id}, c.carol)
    shed = task!(c.carol, Repo.get!(Wx.List, in_folder.id), "Paint the shed")

    # Only invited to the folder: not yet.
    {:ok, %{value: invite}} = Wx.Folders.invite(c.carol, %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => c.ann.email})
    assert {:error, _, _} = link(c.ann, grout, shed)

    {:ok, _} = Router.call("PUT", "folder_memberships/#{invite.id}", %{"revision" => invite.revision, "status" => "accepted"}, c.ann)
    assert {:ok, %{object: l}} = link(c.ann, grout, shed)
    assert l.other_list_id == in_folder.id
  end

  test "refused when the other item is in a list you can't open (or invited to only), deleted, or not there: all the same answer", c do
    grout = task!(c.ann, c.kitchen, "Grout")
    carols = list!(c.carol, "Carol's")
    hidden = task!(c.carol, carols, "Carol's diary")
    refused = link(c.ann, grout, hidden)
    assert {:error, _, _} = refused

    # Invited, not accepted: still can't link to it.
    {:ok, %{value: _}} = Wx.Memberships.invite(c.carol, %{"id" => UUIDv7.generate(), "list_id" => carols.id, "email" => c.ann.email, "role" => "viewer"})
    assert link(c.ann, grout, hidden) == refused

    gone = task!(c.ann, c.recipes, "Old")
    {:ok, _} = Router.call("DELETE", "tasks/#{gone.id}", %{"revision" => reload(gone).revision}, c.ann)
    assert link(c.ann, grout, gone) == refused
    assert link(c.ann, grout, %{id: UUIDv7.generate()}) == refused

    # Bob is in Kitchen but not Recipes: he can't link Kitchen items to Recipes.
    assert link(c.bob, grout, task!(c.ann, c.recipes, "Pesto")) == refused
    assert Repo.aggregate(from(l in Wx.ItemLink, where: l.task_id == ^grout.id), :count) == 0
  end

  test "links in the same list work as before", c do
    a = task!(c.ann, c.kitchen, "Floor plan")
    b = task!(c.ann, c.kitchen, "Measurements")
    {:ok, %{object: l}} = link(c.bob, a, b)
    assert {l.list_id, l.other_list_id} == {c.kitchen.id, c.kitchen.id}
    assert {:error, _, _} = link(c.ann, a, a)
  end

  test "losing access later changes nothing: the link stays and still syncs", c do
    grout = task!(c.ann, c.kitchen, "Grout")
    carols = list!(c.carol, "Carol's")
    m = share!(c.carol, carols, c.ann, "viewer")
    tile = task!(c.carol, carols, "Tile samples")
    {:ok, %{object: l}} = link(c.ann, grout, tile)

    {:ok, _} = Router.call("DELETE", "list_memberships/#{m.id}", %{"revision" => reload(m).revision}, c.carol)
    {:ok, %{objects: [seen]}} = Router.call("GET", "item_links", %{"ids" => [l.id]}, c.ann)
    assert seen.other_task_id == tile.id
  end

  test "someone in the link's list who can't open the other list never gets its title from the API", c do
    grout = task!(c.ann, c.kitchen, "Grout")
    secret = task!(c.ann, c.recipes, "Grandma's secret sauce")
    {:ok, %{object: l}} = link(c.ann, grout, secret)

    {:ok, links} = Router.call("GET", "item_links", %{"ids" => [l.id]}, c.bob)
    {:ok, tasks} = Router.call("GET", "tasks", %{"ids" => [secret.id]}, c.bob)
    {:ok, kitchen_tasks} = Router.call("GET", "tasks/revisions", %{"list_id" => c.kitchen.id}, c.bob)
    {:ok, recipes} = Router.call("GET", "tasks/revisions", %{"list_id" => c.recipes.id}, c.bob)

    payloads = inspect([links, tasks, kitchen_tasks, recipes], limit: :infinity, printable_limit: :infinity)
    refute payloads =~ "secret sauce"
    assert [%{other_task_id: other}] = links.objects
    assert other == secret.id
    assert tasks.objects == [] and recipes.revisions == []
  end
end
