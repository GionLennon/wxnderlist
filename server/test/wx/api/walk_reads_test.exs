defmodule Wx.Api.WalkReadsTest do
  # Reads that make a walk cheaper (docs/load-testing.md): GET root's `personal`
  # fingerprint, so a walk skips the user's own rows when they haven't changed, and
  # GET lists/:id/children, a list's children in one request instead of nine.
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.UUIDv7
  alias Wx.Api.Router

  defp personal(user) do
    {:ok, %{personal: personal}} = Router.request("GET", "root", %{}, user)
    personal
  end

  test "GET root is one query: the root and personal, the same as reading each" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    task!(ann, list, "Tickets")

    {:ok, %{object: root, personal: personal}} = Router.request("GET", "root", %{}, ann)
    assert root == Wx.Api.Json.encode(Wx.Sync.Reads.root(ann))
    assert personal == Wx.Sync.Reads.personal(ann)

    assert {_, 1} = count_queries(fn -> Router.request("GET", "root", %{}, ann) end)
  end

  test "personal moves when the user's own rows change, and not for a change in a shared list" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    {:ok, _} = Router.request("PUT", "list_memberships/#{membership!(bob, list).id}", %{"status" => "accepted", "revision" => membership!(bob, list).revision}, bob)

    start = personal(bob)
    assert start == personal(bob)

    # Ann's to-do bumps Bob's root, but nothing of Bob's own.
    task!(ann, list, "Tickets")
    assert personal(bob) == start

    # A setting: created, changed, deleted; each moves it.
    setting = UUIDv7.generate()
    {:ok, _} = Router.request("POST", "settings", %{"id" => setting, "key" => "theme", "value" => "Nord"}, bob)
    created = personal(bob)
    refute created == start

    {:ok, %{object: row}} = Router.request("PUT", "settings/#{setting}", %{"value" => "Classic", "revision" => 1}, bob)
    changed = personal(bob)
    refute changed == created

    {:ok, _} = Router.request("DELETE", "settings/#{setting}", %{"revision" => row.revision}, bob)
    refute personal(bob) == changed

    # A private folder and a list preference are Bob's too.
    before = personal(bob)
    {:ok, _} = Router.request("POST", "private_folders", %{"id" => UUIDv7.generate(), "title" => "Home"}, bob)
    refute personal(bob) == before

    # Someone else's rows never move Bob's.
    before = personal(bob)
    {:ok, _} = Router.request("POST", "settings", %{"id" => UUIDv7.generate(), "key" => "theme", "value" => "Nord"}, ann)
    assert personal(bob) == before
  end

  test "a list's children in one request: what each kind's revisions say, and the members" do
    ann = user!("ann")
    bob = user!("bob")
    carol = user!("carol")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    task = task!(ann, list, "Tickets")
    {:ok, _} = Router.request("POST", "comments", %{"id" => UUIDv7.generate(), "task_id" => task.id, "text" => "Booked"}, ann)
    {:ok, _} = Router.request("POST", "subtasks", %{"id" => UUIDv7.generate(), "task_id" => task.id, "title" => "Seats", "position" => "a0"}, ann)

    {:ok, reply} = Router.request("GET", "lists/#{list.id}/children", %{}, ann)

    assert Map.keys(reply.revisions) |> Enum.sort() ==
             ~w(comments files item_links links notes pages subtasks tasks)

    for {path, revisions} <- reply.revisions do
      {:ok, %{revisions: alone}} = Router.request("GET", "#{path}/revisions", %{"list_id" => list.id}, ann)
      assert Enum.sort_by(revisions, & &1.id) == Enum.sort_by(alone, & &1.id), path
    end

    assert [%{id: id}] = reply.revisions["tasks"]
    assert id == task.id
    assert length(reply.revisions["comments"]) == 1
    assert length(reply.revisions["subtasks"]) == 1

    {:ok, %{objects: members}} = Router.request("GET", "list_memberships", %{"list_id" => list.id}, ann)
    assert Enum.map(reply.members, & &1.id) == Enum.map(members, & &1.id)

    # An invitee can read it (as the per-kind reads let them); someone else gets nothing.
    {:ok, invited} = Router.request("GET", "lists/#{list.id}/children", %{}, bob)
    assert invited.revisions["tasks"] == reply.revisions["tasks"]

    {:ok, outside} = Router.request("GET", "lists/#{list.id}/children", %{}, carol)
    assert Enum.all?(outside.revisions, fn {_, revisions} -> revisions == [] end)
    assert outside.members == []

    # A deleted to-do takes its children with it.
    {:ok, _} = Router.request("DELETE", "tasks/#{task.id}", %{"revision" => Wx.Repo.get!(Wx.Task, task.id).revision}, ann)
    {:ok, after_delete} = Router.request("GET", "lists/#{list.id}/children", %{}, ann)
    assert Enum.all?(after_delete.revisions, fn {_, revisions} -> revisions == [] end)
  end

  test "children of an id that isn't one: nothing, not a crash" do
    ann = user!("ann")
    {:ok, reply} = Router.request("GET", "lists/not-an-id/children", %{}, ann)
    assert reply.revisions["tasks"] == []
  end
end
