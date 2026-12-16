defmodule Wx.RootRevisionsTest do
  @moduledoc """
  GET /root answers "unchanged" from memory only when the app's `since` is the
  root's latest committed revision; everything else reads the database.
  """
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Api.Router
  alias Wx.RootRevisions

  # PubSub delivers to the process's mailbox at once; this waits until it has handled it.
  defp settled, do: :sys.get_state(RootRevisions)

  test "a committed write raises its roots here, to exactly the database's revision" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    task!(ann, list, "Tickets")
    settled()
    assert RootRevisions.get(ann.root_id) == root!(ann).revision
  end

  test "since the latest: unchanged, without the database" do
    ann = user!("ann")
    list!(ann, "Trip")
    settled()
    current = root!(ann).revision

    {reply, count} = count_queries(fn -> Router.request("GET", "root", %{"since" => current}, ann) end)
    assert {:ok, %{unchanged: true, object: %{revision: ^current}}} = reply
    assert count == 0
  end

  test "since anything older: the full answer from the database" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    settled()
    old = root!(ann).revision
    task!(ann, list, "Tickets")
    settled()

    {:ok, reply} = Router.request("GET", "root", %{"since" => old}, ann)
    refute reply[:unchanged]
    assert reply.object.revision == root!(ann).revision
    assert is_binary(reply.personal)
  end

  test "no since (an older app): the full answer" do
    ann = user!("ann")
    settled()
    {:ok, reply} = Router.request("GET", "root", %{}, ann)
    refute reply[:unchanged]
    assert reply.object.revision == root!(ann).revision
  end

  test "a bump outside a write it can see forgets the root: the database answers" do
    ann = user!("ann")
    list!(ann, "Trip")
    settled()
    current = root!(ann).revision

    {:ok, _} = Wx.Repo.transaction(fn -> Wx.Sync.Tree.bump(%{users: [ann.id]}) end)
    settled()
    assert RootRevisions.get(ann.root_id) == nil

    {:ok, reply} = Router.request("GET", "root", %{"since" => current}, ann)
    refute reply[:unchanged]
    assert reply.object.revision == current + 1
  end

  test "a write that rolled back never says unchanged to anyone it shouldn't" do
    ann = user!("ann")
    list!(ann, "Trip")
    settled()
    current = root!(ann).revision

    {:error, :nope} =
      Wx.Sync.Result.transact(fn ->
        Wx.Sync.Tree.bump(%{users: [ann.id]})
        {:error, :nope}
      end)

    settled()
    assert RootRevisions.get(ann.root_id) == current
    assert {:ok, %{unchanged: true}} = Router.request("GET", "root", %{"since" => current}, ann)
  end

  test "revisions only go up, whatever order they arrive in" do
    id = Ecto.UUID.generate()
    RootRevisions.committed([{id, 7}])
    RootRevisions.committed([{id, 5}])
    settled()
    assert RootRevisions.get(id) == 7
  end
end
