defmodule Wx.ItemDetailsTest do
  @moduledoc "A row's second text on the web (the same as WxCore's TaskRowContent.detail)."
  use Wx.DataCase, async: true
  import Wx.SyncHelpers

  test "a link's host, a file's type and size, a note's page text after its title (not an old note row)" do
    ann = user!("ann")
    list = list!(ann, "Kitchen")
    link = %{task!(ann, list, "Grout colour guide") | kind: "link", url: "https://www.shop.example/grout"}
    file = %{task!(ann, list, "Floor plan.pdf") | kind: "file"}
    note = %{task!(ann, list, "Measurements") | kind: "page"}
    todo = task!(ann, list, "Call")

    Repo.insert!(%Wx.Attachment{id: Wx.UUIDv7.generate(), task_id: file.id, list_id: list.id, uploader_id: ann.id, name: "Floor plan.pdf",
                                content_type: "application/pdf", byte_size: 2_400_000, storage_key: "k", state: "ready", revision: 1})
    Repo.insert!(%Wx.Note{id: Wx.UUIDv7.generate(), task_id: note.id, list_id: list.id, plain_text: "An old note", body: "", revision: 1})
    {:ok, _} = Wx.Pages.create(ann, note.id, [Wx.PageBlocks.text_block("Measurements\nWall 3.40 m\n\nwindow 1.20 m")])

    details = Wx.Web.item_details([link, file, note, todo])
    assert details[link.id] == "shop.example"
    assert details[file.id] == "PDF · 2.4 MB"
    assert details[note.id] == "Wall 3.40 m · window 1.20 m"
    assert details[todo.id] == nil
  end
end
