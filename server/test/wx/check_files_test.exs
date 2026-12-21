defmodule Wx.CheckFilesTest do
  use Wx.DataCase, async: false
  import Wx.SyncHelpers
  alias Wx.Storage.Memory

  defp said, do: ExUnit.CaptureIO.capture_io(fn -> Wx.Release.check_files() end)

  defp file!(user, list, name, state, bytes) do
    task = Wx.Repo.insert!(%Wx.Task{id: Wx.UUIDv7.generate(), list_id: list.id, title: name, position: "a", created_by_id: user.id})

    Wx.Repo.insert!(%Wx.Attachment{
      id: Wx.UUIDv7.generate(), task_id: task.id, list_id: list.id, uploader_id: user.id,
      name: name, content_type: "text/plain", byte_size: bytes, storage_key: "check/#{name}", state: state
    })
  end

  test "counts the files storage doesn't have, or has in another size, but not ones still uploading" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    file!(ann, list, "here", "ready", 3)
    Memory.put("check/here", "abc")
    assert said() == "files 1 missing 0\n"

    file!(ann, list, "gone", "ready", 3)
    file!(ann, list, "cut", "ready", 3)
    Memory.put("check/cut", "ab")
    file!(ann, list, "uploading", "pending", 3)
    assert said() == "files 3 missing 2\n"
  end

  @tag :tmp_dir
  test "copies files and profile pictures into a folder, only whole ones", %{tmp_dir: dir} do
    ann = user!("ann")
    list = list!(ann, "Trip")
    for {name, bytes} <- [{"here", "abc"}, {"cut", "ab"}], do: file!(ann, list, name, "ready", 3) && Memory.put("check/#{name}", bytes)
    file!(ann, list, "gone", "ready", 3)
    Memory.put("avatars/ann/1", "picture")
    ann |> Ecto.Changeset.change(avatar_key: "avatars/ann/1") |> Wx.Repo.update!()

    assert ExUnit.CaptureIO.capture_io(fn -> Wx.Release.save_files(dir) end) == "files 4 missing 2\n"
    assert {File.read!(Path.join(dir, "check/here")), File.read!(Path.join(dir, "avatars/ann/1")), File.ls!(Path.join(dir, "check"))} == {"abc", "picture", ["here"]}
  end
end
