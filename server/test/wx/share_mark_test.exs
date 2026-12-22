defmodule Wx.ShareMarkTest do
  @moduledoc "The sidebar's shared mark: the cases in fixtures/share_mark.json (WxCore passes the same ones)."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Folders, FolderMembership, ListMembership, Repo, ShareMark, User, UUIDv7}

  @fixture Path.expand("../../../fixtures/share_mark.json", __DIR__) |> File.read!() |> Jason.decode!()

  for c <- @fixture["cases"] do
    @case c
    test c["name"] do
      me = user!("me")
      id = target!(me, @case["folder"])

      for %{"user" => name} = m <- @case["members"], name != "me" do
        row = %{id: UUIDv7.generate(), user_id: member!(me, name, m["kind"]), role: "editor", status: m["status"] || "accepted", sidebar_position: "a0"}
        if @case["folder"],
          do: Repo.insert!(struct!(FolderMembership, Map.put(row, :shared_folder_id, id))),
          else: Repo.insert!(struct!(ListMembership, Map.put(row, :list_id, id)))
      end

      mark = ShareMark.marks(me, [id], [id])[id]
      assert (mark && Atom.to_string(mark)) == @case["mark"]
    end
  end

  defp target!(me, false), do: list!(me, "Trip").id

  defp target!(me, true) do
    {:ok, %{value: folder}} = Folders.create_shared(me, %{"id" => UUIDv7.generate(), "title" => "Home"})
    folder.id
  end

  # No kind: there is no such user (deleted, or not synced yet in the apps).
  defp member!(_me, _name, nil), do: UUIDv7.generate()
  defp member!(_me, name, "person"), do: user!(name).id
  # Whose agent it is makes no difference to the mark.
  defp member!(me, name, "agent") do
    {:ok, %User{} = agent} = Wx.Agents.create_identity(me, name, nil)
    agent.id
  end
end
