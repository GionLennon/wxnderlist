defmodule Wx.MCPForkTest do
  # What the fork added to the web app (nested folders, shopping lists, places) is also in MCP.
  use Wx.DataCase, async: false
  import Wx.SyncHelpers
  alias Wx.MCP

  test "folders inside folders: create, list, move" do
    user = user!("Ann")
    assert {:ok, %{folder: home}} = MCP.call("create_folder", %{"title" => "Home"}, user)
    assert {:ok, %{folder: kitchen}} = MCP.call("create_folder", %{"title" => "Kitchen", "parent" => "home"}, user)
    assert {:ok, %{folder: top}} = MCP.call("create_folder", %{"title" => "Top"}, user)

    assert {:ok, %{folders: folders}} = MCP.call("folders", %{}, user)
    assert Enum.find(folders, &(&1.id == kitchen)).parent_id == home
    assert Enum.find(folders, &(&1.id == home)).parent_id == nil

    assert {:ok, _} = MCP.call("update_folder", %{"folder" => "Kitchen", "parent" => top, "title" => "Cooking"}, user)
    assert {:ok, %{folders: folders}} = MCP.call("folders", %{}, user)
    assert %{title: "Cooking", parent_id: ^top} = Enum.find(folders, &(&1.id == kitchen))

    assert {:ok, _} = MCP.call("update_folder", %{"folder" => kitchen, "parent" => "none"}, user)
    assert {:ok, %{folders: folders}} = MCP.call("folders", %{}, user)
    assert Enum.find(folders, &(&1.id == kitchen)).parent_id == nil

    # Never inside itself, or an unknown folder.
    assert {:error, _} = MCP.call("update_folder", %{"folder" => home, "parent" => home}, user)
    assert {:error, _} = MCP.call("create_folder", %{"title" => "X", "parent" => "nope"}, user)
    assert {:error, _} = MCP.call("create_folder", %{"title" => "X", "shared" => true, "parent" => home}, user)

    list = list!(user, "Pantry")
    assert {:ok, _} = MCP.call("update_list", %{"list" => list.id, "folder" => kitchen}, user)

    # Deleting a folder keeps its lists and lifts its subfolders.
    assert {:ok, %{folder: inner}} = MCP.call("create_folder", %{"title" => "Inner", "parent" => "Top"}, user)
    assert {:ok, %{deleted: ^top}} = MCP.call("delete_folder", %{"folder" => "Top"}, user)
    assert {:ok, %{folders: folders}} = MCP.call("folders", %{}, user)
    refute Enum.any?(folders, &(&1.id == top))
    assert Enum.find(folders, &(&1.id == inner)).parent_id == nil
    assert {:error, _} = MCP.call("delete_folder", %{"folder" => "Top"}, user)
    assert {:ok, %{lists: lists}} = MCP.call("lists", %{}, user)
    assert %{folder: %{id: ^kitchen, parent_id: nil}} = Enum.find(lists, &(&1.id == list.id))
  end

  test "shopping lists: the switch, aisles, a name that is there comes back" do
    user = user!("Ann")
    list = list!(user, "Shop")

    assert {:ok, _} = MCP.call("update_list", %{"list" => list.id, "shopping" => true}, user)
    assert {:ok, %{lists: lists}} = MCP.call("lists", %{}, user)
    assert Enum.find(lists, &(&1.id == list.id)).shopping

    assert {:ok, %{added: %{id: id, aisle: aisle}}} = MCP.call("add_task", %{"list" => list.id, "title" => "Milch", "literal" => true}, user)
    assert aisle == "dairy"

    assert {:ok, _} = MCP.call("update_task", %{"task" => id, "completed" => true}, user)
    assert {:ok, %{added: %{id: ^id, completed: false}, reused: "back"}} = MCP.call("add_task", %{"list" => list.id, "title" => "milch"}, user)
    assert {:ok, %{added: %{id: ^id}, reused: "open"}} = MCP.call("add_task", %{"list" => list.id, "title" => "Milch"}, user)
    assert {:ok, %{added: %{id: other}}} = MCP.call("add_task", %{"list" => list.id, "title" => "Milch", "add_anyway" => true}, user)
    assert other != id

    assert {:ok, %{updated: %{aisle: "household", aisle_name: "Household"}}} = MCP.call("update_task", %{"task" => id, "aisle" => "household"}, user)
    assert {:error, _} = MCP.call("update_task", %{"task" => id, "aisle" => "moon"}, user)

    # An ordinary list adds twice, and shows no aisle; the Inbox can't be a shopping list.
    plain = list!(user, "Plain")
    assert {:ok, %{added: t1}} = MCP.call("add_task", %{"list" => plain.id, "title" => "Milch", "literal" => true}, user)
    assert {:ok, %{added: t2}} = MCP.call("add_task", %{"list" => plain.id, "title" => "Milch", "literal" => true}, user)
    assert t1.id != t2.id
    refute Map.has_key?(t1, :aisle)
    assert {:error, _} = MCP.call("update_list", %{"list" => "Inbox", "shopping" => true}, user)
  end

  test "a reminder at a place: set, change, show, take off, beside the time reminder" do
    user = user!("Ann")
    list = list!(user)
    t = task!(user, list)
    place = %{"latitude" => 47.05, "longitude" => 8.31, "radius" => 150, "name" => "Migros"}

    assert {:ok, %{updated: %{place: %{name: "Migros", latitude: 47.05, longitude: 8.31, radius: 150, trigger: "arrive"}, reminder: nil}}} =
             MCP.call("update_task", %{"task" => t.id, "place" => place}, user)

    assert {:ok, %{updated: %{place: %{trigger: "leave", radius: 150}}}} =
             MCP.call("update_task", %{"task" => t.id, "place" => Map.put(place, "trigger", "leave")}, user)

    # The time reminder is separate, and neither disturbs the other.
    assert {:ok, %{updated: %{reminder: "2030-09-10T10:00:00" <> _, place: %{name: "Migros"}}}} =
             MCP.call("update_task", %{"task" => t.id, "reminder" => "2030-09-10T10:00:00Z"}, user)

    assert {:ok, %{place: %{name: "Migros"}}} = MCP.call("task", %{"task" => t.id}, user)

    assert {:error, _} = MCP.call("update_task", %{"task" => t.id, "place" => %{"latitude" => 99, "longitude" => 8}}, user)
    assert {:error, _} = MCP.call("update_task", %{"task" => t.id, "place" => %{"latitude" => 47, "longitude" => 8, "radius" => 10}}, user)

    assert {:ok, %{updated: %{reminder: "2030" <> _} = updated}} = MCP.call("update_task", %{"task" => t.id, "place" => "none"}, user)
    refute Map.has_key?(updated, :place)
  end
end
