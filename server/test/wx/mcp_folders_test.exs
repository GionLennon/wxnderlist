defmodule Wx.MCPFoldersTest do
  @moduledoc "The MCP tools for folders inside a shared folder, and for sharing a private one."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Folders, Memberships, MCP, UUIDv7}

  defp ok!(name, args, user) do
    assert {:ok, body} = MCP.call(name, args, user)
    body
  end

  defp folder!(title, args \\ %{}, user), do: ok!("create_folder", Map.put(args, "title", title), user).folder
  defp row(user, id), do: Enum.find(ok!("folders", %{}, user).folders, &(&1.id == id))
  defp scopes(args, user), do: MCP.Scopes.required(%{"method" => "tools/call", "params" => %{"name" => "update_folder", "arguments" => args}}, user)

  test "folders inside a shared folder: made, listed, changed, moved and deleted" do
    ann = user!("ann")
    home = folder!("Home", %{"shared" => true}, ann)
    kitchen = folder!("Kitchen", %{"parent" => "home"}, ann)
    recipes = folder!("Recipes", %{"parent" => kitchen}, ann)
    assert %{shared: true, parent_id: ^home, shared_folder_id: ^home} = row(ann, kitchen)
    assert %{parent_id: ^kitchen, title: "Recipes"} = row(ann, recipes)
    assert {:error, _} = MCP.call("create_folder", %{"title" => "Deep", "parent" => recipes}, ann)

    ok!("update_folder", %{"folder" => "Recipes", "title" => "Meals", "color" => "green", "parent" => "none"}, ann)
    assert %{parent_id: ^home, title: "Meals", color: "green"} = row(ann, recipes)
    ok!("update_folder", %{"folder" => recipes, "parent" => "Kitchen"}, ann)
    assert %{parent_id: ^kitchen, color: "green"} = row(ann, recipes)

    # It stays in its shared folder, and the shared folder itself isn't changed here.
    mine = folder!("Mine", ann)
    assert {:error, _} = MCP.call("update_folder", %{"folder" => recipes, "parent" => mine}, ann)
    assert {:error, _} = MCP.call("update_folder", %{"folder" => home, "title" => "House"}, ann)
    assert {:error, _} = MCP.call("delete_folder", %{"folder" => home}, ann)
    assert {:error, _} = MCP.call("create_folder", %{"title" => "X", "parent" => "nowhere"}, ann)

    ok!("delete_folder", %{"folder" => kitchen}, ann)
    assert row(ann, kitchen) == nil
    assert %{parent_id: ^home} = row(ann, recipes)
  end

  test "a list moves between the folders inside a shared one, in from outside, and out" do
    ann = user!("ann")
    home = folder!("Home", %{"shared" => true}, ann)
    kitchen = folder!("Kitchen", %{"parent" => home}, ann)
    list = list!(ann, "Soups")

    ok!("update_list", %{"list" => list.id, "folder" => kitchen}, ann)
    assert %{shared_folder_id: ^home, subfolder_id: ^kitchen} = reload(list)
    assert %{folder: %{id: ^home, subfolder: %{id: ^kitchen, title: "Kitchen"}}} = Enum.find(ok!("lists", %{}, ann).lists, &(&1.id == list.id))
    ok!("update_list", %{"list" => list.id, "folder" => home}, ann)
    assert %{shared_folder_id: ^home, subfolder_id: nil} = reload(list)
    ok!("update_list", %{"list" => list.id, "folder" => kitchen}, ann)
    ok!("update_list", %{"list" => list.id, "folder" => "none"}, ann)
    assert %{shared_folder_id: nil, subfolder_id: nil} = reload(list)
  end

  test "sharing a private folder, or putting it in a shared one, says what went along and needs the sharing scope" do
    [ann, bob] = Enum.map(~w(ann bob), &user!/1)
    home = folder!("Home", ann)
    kitchen = folder!("Kitchen", %{"parent" => home}, ann)
    list = list!(ann, "Soups")
    ok!("update_list", %{"list" => list.id, "folder" => kitchen}, ann)

    share = %{"folder" => home, "shared" => true}
    assert scopes(share, ann) == ["wx:write", "wx:share"]
    assert %{updated: shared, folders_along: ["Kitchen"], lists_along: ["Soups"], lists_left_out: []} = ok!("update_folder", share, ann)
    assert %{shared: true, title: "Home"} = row(ann, shared)
    assert %{shared_folder_id: ^shared, subfolder_id: ^kitchen} = reload(list)

    {:ok, %{value: m}} = Folders.invite(ann, %{"id" => UUIDv7.generate(), "shared_folder_id" => shared, "email" => bob.email, "role" => "viewer"})
    {:ok, _} = Folders.update_membership(bob, m.id, %{"revision" => m.revision, "status" => "accepted"})
    trips = folder!("Trips", ann)
    packing = list!(ann, "Packing")
    mine = membership!(ann, packing)
    {:ok, _} = Memberships.update(ann, mine.id, %{"revision" => mine.revision, "private_folder_id" => trips})

    into = %{"folder" => "Trips", "parent" => kitchen}
    assert scopes(into, ann) == ["wx:write", "wx:share"]
    assert %{updated: ^trips, lists_along: ["Packing"], gained_access: ["bob"]} = ok!("update_folder", into, ann)
    assert %{parent_id: ^kitchen, shared: true} = row(ann, trips)

    # Moving it inside the shared folder changes nobody's access; nor does nesting private folders.
    assert scopes(%{"folder" => trips, "parent" => "none"}, ann) == ["wx:write"]
    assert scopes(%{"folder" => trips, "parent" => shared}, ann) == ["wx:write"]
    a = folder!("A", ann)
    b = folder!("B", ann)
    assert scopes(%{"folder" => a, "parent" => b}, ann) == ["wx:write"]

    # Bob may look, not change.
    assert {:error, _} = MCP.call("create_folder", %{"title" => "No", "parent" => shared}, bob)
  end
end
