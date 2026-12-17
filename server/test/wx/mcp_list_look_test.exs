defmodule Wx.MCPListLookTest do
  # The icon and colour of a list or folder are in MCP too: read in lists, list and folders; set with
  # update_list and update_folder; found with icons.
  use Wx.DataCase, async: false
  import Wx.SyncHelpers
  alias Wx.MCP

  test "icons finds English and German words, with a typo, and lists the colours" do
    user = user!("Ann")
    assert {:ok, %{icons: [first | _], colors: colors}} = MCP.call("icons", %{"query" => "kaffe"}, user)
    assert first.name == "coffee" and first.title == "Coffee" and first.title_de == "Kaffee"
    assert length(colors) == 12 and %{key: "blue", hex: "#3B82F6", de: "Blau"} in colors
    assert {:ok, %{icons: all}} = MCP.call("icons", %{}, user)
    assert length(all) == 30
    assert {:ok, %{icons: []}} = MCP.call("icons", %{"query" => "xqzv"}, user)
  end

  test "update_list sets and takes away an icon and a colour; lists and list show them" do
    user = user!("Ann")
    list = list!(user, "Trips")
    assert {:ok, _} = MCP.call("update_list", %{"list" => "Trips", "icon" => "plane", "color" => "blue"}, user)
    assert {:ok, %{lists: lists}} = MCP.call("lists", %{}, user)
    mine = Enum.find(lists, &(&1.id == list.id))
    assert {mine.icon, mine.color} == {"plane", "blue"}
    assert {:ok, %{icon: "plane", color: "blue"}} = MCP.call("list", %{"list" => "Trips"}, user)
    # Only what is given changes; "none" takes it away.
    assert {:ok, _} = MCP.call("update_list", %{"list" => "Trips", "color" => "none"}, user)
    assert {:ok, %{icon: "plane", color: nil}} = MCP.call("list", %{"list" => "Trips"}, user)
    assert {:error, _} = MCP.call("update_list", %{"list" => "Trips", "icon" => "not-an-icon"}, user)
  end

  test "update_folder does the same for a private folder, and folders and a list's folder show it" do
    user = user!("Ann")
    assert {:ok, %{folder: id}} = MCP.call("create_folder", %{"title" => "Holidays"}, user)
    assert {:ok, _} = MCP.call("update_folder", %{"folder" => "Holidays", "icon" => "ship", "color" => "teal"}, user)
    assert {:ok, %{folders: folders}} = MCP.call("folders", %{}, user)
    f = Enum.find(folders, &(&1.id == id))
    assert {f.icon, f.color} == {"ship", "teal"}
    assert {:ok, _} = MCP.call("update_folder", %{"folder" => "Holidays", "icon" => ""}, user)
    assert {:ok, %{folders: folders}} = MCP.call("folders", %{}, user)
    assert Enum.find(folders, &(&1.id == id)).icon == nil
  end

  test "the icons tool is read-only: allowed with a read-only grant" do
    call = fn name -> %{"method" => "tools/call", "params" => %{"name" => name, "arguments" => %{}}} end
    assert MCP.Scopes.required(call.("icons")) == ["wx:read"]
    assert MCP.Scopes.required(call.("update_list")) == ["wx:write"]
  end
end
