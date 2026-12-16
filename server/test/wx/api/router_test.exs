defmodule Wx.Api.RouterTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Api.Router
  alias Wx.UUIDv7

  setup do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Groceries")
    share!(ann, list, bob)
    {:ok, ann: ann, bob: bob, list: reload(list)}
  end

  test "the walk's reads", %{ann: ann, bob: bob, list: list} do
    task = task!(ann, list, "Oat milk")

    assert {:ok, %{object: %{type: "root", revision: r}}} = Router.call("GET", "/v1/root", %{}, ann)
    assert r > 1
    assert {:ok, %{object: %{type: "user", id: id}}} = Router.call("GET", "/user", %{}, ann)
    assert id == ann.id

    {:ok, %{objects: memberships}} = Router.call("GET", "/list_memberships", %{}, ann)
    assert length(memberships) == 2
    assert Enum.all?(memberships, &(&1.user_id == ann.id))

    {:ok, %{objects: members}} = Router.call("GET", "/list_memberships", %{"list_id" => list.id}, ann)
    assert members |> Enum.map(& &1.user_id) |> Enum.sort() == Enum.sort([ann.id, bob.id])

    assert {:ok, %{objects: [%{id: list_id}]}} = Router.call("GET", "/lists", %{"ids" => list.id}, bob)
    assert list_id == list.id

    assert {:ok, %{revisions: [%{id: tid, revision: 1}]}} =
             Router.call("GET", "/tasks/revisions", %{"list_id" => list.id}, bob)

    assert tid == task.id

    assert {:ok, %{objects: [%{title: "Oat milk"}]}} = Router.call("GET", "/tasks", %{"ids" => [task.id]}, bob)
    assert {:ok, %{objects: [_]}} = Router.call("GET", "/tasks", %{"list_id" => list.id}, bob)

    assert {:ok, %{objects: users}} = Router.call("GET", "/users", %{"ids" => "#{ann.id},#{bob.id}"}, bob)
    assert length(users) == 2
  end

  test "create, update with conflict, delete", %{ann: ann, bob: bob, list: list} do
    id = UUIDv7.generate()
    params = %{"id" => id, "list_id" => list.id, "title" => "Bread"}

    assert {:ok, %{object: %{id: ^id, revision: 1}, changes: [_]}} = Router.call("POST", "/tasks", params, ann)
    # A retried create returns the same object.
    assert {:ok, %{object: %{id: ^id, revision: 1}}} = Router.call("POST", "/tasks", params, ann)

    assert {:ok, %{object: %{revision: 2, title: "Sourdough"}}} =
             Router.call("PUT", "/tasks/#{id}", %{"revision" => 1, "title" => "Sourdough"}, bob)

    assert {:error, 409, %{error: "conflict", current: %{revision: 2, title: "Sourdough"}}} =
             Router.call("PUT", "/tasks/#{id}", %{"revision" => 1, "title" => "Rye"}, ann)

    assert {:ok, %{object: %{deleted_at: deleted_at}}} =
             Router.call("DELETE", "/tasks/#{id}", %{"revision" => 2}, ann)

    assert deleted_at
    assert {:ok, %{revisions: []}} = Router.call("GET", "/tasks/revisions", %{"list_id" => list.id}, ann)
    assert {:error, 404, _} = Router.call("PUT", "/tasks/#{id}", %{"revision" => 3, "title" => "x"}, ann)
  end

  test "creating a list returns the list and the owner membership", %{ann: ann} do
    id = UUIDv7.generate()

    assert {:ok, %{object: %{type: "list", id: ^id}, changes: changes}} =
             Router.call("POST", "/lists", %{"id" => id, "title" => "Trip"}, ann)

    assert Enum.map(changes, & &1.type) |> Enum.sort() == ["list", "list_membership"]
  end

  test "losing access removes the list and its to-dos from every read", %{ann: ann, bob: bob, list: list} do
    task = task!(ann, list, "Oat milk")
    m = membership!(bob, list)

    assert {:ok, _} = Router.call("DELETE", "/list_memberships/#{m.id}", %{"revision" => m.revision}, ann)

    {:ok, %{objects: memberships}} = Router.call("GET", "/list_memberships", %{}, bob)
    refute Enum.any?(memberships, &(&1.list_id == list.id))
    assert {:ok, %{objects: []}} = Router.call("GET", "/lists", %{"ids" => [list.id]}, bob)
    assert {:ok, %{revisions: []}} = Router.call("GET", "/tasks/revisions", %{"list_id" => list.id}, bob)
    assert {:ok, %{objects: []}} = Router.call("GET", "/tasks", %{"ids" => [task.id]}, bob)
    assert {:ok, %{objects: []}} = Router.call("GET", "/list_memberships", %{"list_id" => list.id}, bob)
  end

  test "pending invitees read the list and its to-dos, change nothing, and are told of changes", %{ann: ann} do
    cat = user!("cat")
    list = list!(ann, "Party")
    task = task!(ann, list, "Balloons")

    {:ok, %{object: invite}} =
      Router.call("POST", "/list_memberships", %{"id" => UUIDv7.generate(), "list_id" => list.id, "email" => cat.email}, ann)

    # The invitation downloads the list (the apps hide it until accepted).
    assert invite.status == "pending"
    assert {:ok, %{objects: [%{title: "Party"}]}} = Router.call("GET", "/lists", %{"ids" => list.id}, cat)
    assert {:ok, %{revisions: [_]}} = Router.call("GET", "/tasks/revisions", %{"list_id" => list.id}, cat)
    # Ann's name, not "Someone".
    assert {:ok, %{objects: [%{name: _}]}} = Router.call("GET", "/users", %{"ids" => ann.id}, cat)

    # Changing anything still needs an accepted membership.
    assert {:error, 404, _} =
             Router.call("PUT", "/tasks/#{task.id}", %{"revision" => task.revision, "title" => "Cake"}, cat)

    # A change in the list moves Cat's membership, so Cat's next sync walks it.
    before = Repo.get!(Wx.ListMembership, invite.id).revision
    {:ok, _} = Router.call("PUT", "/tasks/#{task.id}", %{"revision" => task.revision, "title" => "Balloons!"}, ann)
    assert Repo.get!(Wx.ListMembership, invite.id).revision > before

    assert {:ok, %{object: %{status: "accepted"}}} =
             Router.call("PUT", "/list_memberships/#{invite.id}", %{"revision" => Repo.get!(Wx.ListMembership, invite.id).revision, "status" => "accepted"}, cat)

    assert {:ok, %{revisions: [_]}} = Router.call("GET", "/tasks/revisions", %{"list_id" => list.id}, cat)
  end

  test "moving a to-do keeps its id and shows up only in the new list", %{ann: ann, bob: bob, list: list} do
    private = list!(ann, "Private")
    task = task!(ann, list, "Oat milk")

    assert {:ok, %{object: %{id: id, list_id: new_list}}} =
             Router.call("PUT", "/tasks/#{task.id}", %{"revision" => task.revision, "list_id" => private.id}, ann)

    assert id == task.id and new_list == private.id
    assert {:ok, %{revisions: []}} = Router.call("GET", "/tasks/revisions", %{"list_id" => list.id}, bob)
    assert {:ok, %{revisions: [_]}} = Router.call("GET", "/tasks/revisions", %{"list_id" => private.id}, ann)
  end

  test "other people's sidebar placement is masked, and sending the mask back changes nothing", %{ann: ann, bob: bob, list: list} do
    bob_m = membership!(bob, list)
    {:ok, _} = Wx.Memberships.update(bob, bob_m.id, %{"revision" => bob_m.revision, "sidebar_position" => "Zz"})

    {:ok, %{objects: members}} = Router.call("GET", "/list_memberships", %{"list_id" => list.id}, ann)
    seen_by_ann = Enum.find(members, &(&1.user_id == bob.id))
    assert seen_by_ann.sidebar_position == "a0"

    {:ok, %{objects: mine}} = Router.call("GET", "/list_memberships", %{"list_id" => list.id}, bob)
    assert Enum.find(mine, &(&1.user_id == bob.id)).sidebar_position == "Zz"

    # Ann (owner) sends the whole object back with a new role: the placeholder is ignored.
    params = seen_by_ann |> Map.new(fn {k, v} -> {to_string(k), v} end) |> Map.put("role", "viewer")
    assert {:ok, %{object: %{role: "viewer"}}} = Router.call("PUT", "/list_memberships/#{bob_m.id}", params, ann)
    assert reload(bob_m).sidebar_position == "Zz"
  end

  test "bad input is a 422, unknown routes a 404", %{ann: ann} do
    assert {:error, 422, %{error: "invalid"}} = Router.call("POST", "/tasks", %{"id" => "not-a-uuid"}, ann)
    assert {:error, 422, _} = Router.call("PUT", "/tasks/#{UUIDv7.generate()}", %{}, ann)
    assert {:error, 404, %{error: "no_route"}} = Router.call("GET", "/nope", %{}, ann)
  end
end
