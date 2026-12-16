defmodule Wx.SidebarQueriesTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Folders, Lists, Memberships, UUIDv7, Web}

  defp folder!(user, title) do
    {:ok, %{value: folder}} = Folders.create_shared(user, %{"id" => UUIDv7.generate(), "title" => title})
    {:ok, %{value: list}} = Lists.create(user, %{"id" => UUIDv7.generate(), "title" => "In #{title}", "shared_folder_id" => folder.id})
    task!(user, list, "Today", %{"due_date" => "2026-12-13"})
    folder
  end

  defp invite!(owner, invitee, folder) do
    {:ok, %{value: m}} = Folders.invite(owner, %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => invitee.email, "role" => "editor"})
    m
  end

  defp join!(owner, invitee, folder) do
    m = invite!(owner, invitee, folder)
    {:ok, %{value: m}} = Folders.update_membership(invitee, m.id, %{"revision" => m.revision, "status" => "accepted"})
    m
  end

  defp folder_titles(user), do: for({:shared_folder, f, lists} <- Web.sidebar(user).items, do: {f.title, Enum.map(lists, &elem(&1, 0).title)})

  test "the sidebar and the lists tool ask the database as often for 25 folders and invitations as for one" do
    ann = user!("ann")
    bob = user!("bob")

    add = fn n ->
      join!(ann, bob, folder!(ann, "Home #{n}"))
      invite!(ann, bob, folder!(ann, "Maybe #{n}"))
      {:ok, _} = Memberships.invite(ann, %{"id" => UUIDv7.generate(), "list_id" => list!(ann, "Asked #{n}").id, "email" => bob.email, "role" => "editor"})
    end

    add.(1)
    {_, sidebar} = count_queries(fn -> Web.sidebar(bob) end)
    {_, tool} = count_queries(fn -> Wx.MCP.call("lists", %{}, bob) end)
    Enum.each(2..25, add)
    {result, sidebar_after} = count_queries(fn -> Web.sidebar(bob) end)
    {{:ok, lists}, tool_after} = count_queries(fn -> Wx.MCP.call("lists", %{}, bob) end)

    assert length(result.invitations) == 50
    assert Enum.count(result.items, &match?({:shared_folder, _, [_]}, &1)) == 25
    assert {sidebar_after, tool_after} == {sidebar, tool}
    # What's due in the 25 joined folders, not in the 25 he's only invited to.
    assert Enum.find(Web.smart_counts(bob, ["today"], ~D[2026-12-13]), &match?({"today", _}, &1)) == {"today", 25}
    assert length(lists.lists) == 26
  end

  test "an invitation's folder and one he was removed from show no lists" do
    ann = user!("ann")
    bob = user!("bob")
    home = folder!(ann, "Home")
    trip = folder!(ann, "Trip")
    join!(ann, bob, home)
    m = join!(ann, bob, trip)
    invite!(ann, bob, folder!(ann, "Maybe"))
    assert Enum.sort(folder_titles(bob)) == [{"Home", ["In Home"]}, {"Trip", ["In Trip"]}]

    {:ok, _} = Folders.delete_membership(ann, m.id, %{"revision" => reload(m).revision})
    assert folder_titles(bob) == [{"Home", ["In Home"]}]
    assert Enum.sort(Enum.map(Web.readable_lists(bob), & &1.title)) == ["In Home", "Inbox"]
    assert Wx.Sync.Reads.lists_in_folders(bob, [trip.id]) == []
  end
end
