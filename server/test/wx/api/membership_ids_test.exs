defmodule Wx.Api.MembershipIdsTest do
  # A client holding a membership at an unknown revision fetches it by id and
  # merges it: it must get that one, not every membership of the asker's.
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.UUIDv7
  alias Wx.Api.Router

  defp ids(reply), do: Enum.map(reply.objects, & &1.id)

  test "list memberships by id: just those asked for, of lists the asker can read" do
    ann = user!("ann")
    bob = user!("bob")
    carol = user!("carol")
    list = list!(ann, "Trip")
    other = list!(ann, "Camping")
    bobs = share!(ann, list, bob)
    _ = share!(ann, other, bob)

    assert {:ok, reply} = Router.request("GET", "list_memberships", %{"ids" => [bobs.id]}, ann)
    assert ids(reply) == [bobs.id]
    assert {:ok, reply} = Router.request("GET", "list_memberships", %{"ids" => [bobs.id]}, bob)
    assert ids(reply) == [bobs.id]
    assert {:ok, reply} = Router.request("GET", "list_memberships", %{"ids" => [bobs.id]}, carol)
    assert ids(reply) == []
    # Without ids: still the asker's own.
    assert {:ok, reply} = Router.request("GET", "list_memberships", %{}, bob)
    assert length(reply.objects) == 3
  end

  test "folder memberships by id: just those asked for, of folders the asker is in" do
    ann = user!("ann")
    bob = user!("bob")
    carol = user!("carol")
    folder = UUIDv7.generate()
    assert {:ok, _} = Router.request("POST", "shared_folders", %{"id" => folder, "title" => "Family"}, ann)
    invite = UUIDv7.generate()

    assert {:ok, _} =
             Router.request("POST", "folder_memberships", %{"id" => invite, "shared_folder_id" => folder, "email" => bob.email}, ann)

    assert {:ok, reply} = Router.request("GET", "folder_memberships", %{"ids" => [invite]}, ann)
    assert ids(reply) == [invite]
    assert {:ok, reply} = Router.request("GET", "folder_memberships", %{"ids" => [invite]}, bob)
    assert ids(reply) == [invite]
    assert {:ok, reply} = Router.request("GET", "folder_memberships", %{"ids" => [invite]}, carol)
    assert ids(reply) == []
    assert {:ok, reply} = Router.request("GET", "folder_memberships", %{}, ann)
    assert length(reply.objects) == 1
    refute invite in ids(reply)
  end
end
