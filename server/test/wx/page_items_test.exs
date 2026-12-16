defmodule Wx.PageItemsTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers

  # Every item's detail is its page: a page item's text is written there, not as a note row.
  test "a page item made through MCP holds its text on its page" do
    ann = user!("ann")
    list = list!(ann, "Research")

    {:ok, %{added: %{id: id, kind: "page"}}} =
      Wx.MCP.call("add_item", %{"list" => list.id, "kind" => "page", "title" => "Grout", "text" => "Warm greys\nNot white"}, ann)

    assert [%{"kind" => "text", "text" => "Warm greys\nNot white"}] = Wx.Pages.blocks(Wx.Pages.for_task(ann, id))
    assert Wx.Repo.all(from n in Wx.Note, where: n.task_id == ^id) == []
  end

  # A client may still have the tool list from when page items were notes.
  test "add_item's old kind \"note\" makes a page item" do
    ann = user!("ann")
    list = list!(ann, "Research")

    {:ok, %{added: %{id: id, kind: "page"}}} =
      Wx.MCP.call("add_item", %{"list" => list.id, "kind" => "note", "title" => "Grout", "text" => "Warm greys"}, ann)

    assert [%{"kind" => "text", "text" => "Warm greys"}] = Wx.Pages.blocks(Wx.Pages.for_task(ann, id))
    assert {:error, "kind is page or link; a to-do is add_task."} = Wx.MCP.call("add_item", %{"list" => list.id, "kind" => "poem", "title" => "x"}, ann)
  end
end
