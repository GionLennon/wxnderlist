defmodule Wx.PermissionsTest do
  use Wx.DataCase, async: true

  import Ecto.Query
  import Wx.SyncHelpers
  alias Wx.{ListMembership, Lists, Memberships, Permissions, Tasks, UUIDv7}
  alias Wx.Sync.Reads

  # The same table WxCore's Roles passes (core/Tests/WxCoreTests/RolesTests.swift).
  @fixture Path.expand("../../../fixtures/roles.json", __DIR__) |> File.read!() |> Jason.decode!()
  @external_resource Path.expand("../../../fixtures/roles.json", __DIR__)

  # "editor+can_invite" is an editor whose can_invite is set.
  defp member(key) do
    case String.split(key, "+") do
      [role, "can_invite"] -> %ListMembership{role: role, status: "accepted", can_invite: true}
      [role] -> %ListMembership{role: role, status: "accepted"}
    end
  end

  describe "roles.json" do
    test "the roles and actions are the server's" do
      assert @fixture["roles"] == Permissions.roles()
      assert @fixture["roles"] == ListMembership.roles()
      assert @fixture["actions"] == Enum.map(Permissions.actions(), &Atom.to_string/1)
    end

    for {key, actions} <- @fixture["capabilities"], action <- @fixture["actions"] do
      @key key
      @action action
      @expected action in actions
      test "can?: #{key} #{action} is #{@expected}" do
        assert Permissions.can?(member(@key), String.to_existing_atom(@action)) == @expected
      end
    end

    for {key, granted} <- @fixture["grants"], role <- @fixture["roles"] do
      @key key
      @role role
      @expected role in granted
      test "can_grant?: #{key} gives #{role} is #{@expected}" do
        assert Permissions.can_grant?(member(@key), @role) == @expected
      end
    end

    for {key, managed} <- @fixture["manages"], role <- @fixture["roles"] do
      @key key
      @role role
      @expected role in managed
      test "can_manage?: #{key} on a #{role} is #{@expected}" do
        assert Permissions.can_manage?(member(@key), %ListMembership{role: @role, status: "accepted"}) == @expected
      end
    end
  end

  describe "can?/2" do
    test "nothing is granted to an unknown role" do
      for action <- Permissions.actions(), do: refute(Permissions.can?(%ListMembership{role: "boss", status: "accepted"}, action))
      refute Permissions.can_grant?(member("owner"), "boss")
    end

    test "editors invite only with can_invite" do
      assert Permissions.can?(%ListMembership{role: "editor", status: "accepted", can_invite: true}, :invite)
      refute Permissions.can?(%ListMembership{role: "editor", status: "accepted", can_invite: false}, :invite)
      refute Permissions.can?(%ListMembership{role: "commenter", status: "accepted", can_invite: true}, :invite)
    end

    test "pending, deleted and missing memberships grant nothing" do
      for action <- Permissions.actions() do
        refute Permissions.can?(%ListMembership{role: "owner", status: "pending"}, action)
        refute Permissions.can?(%ListMembership{role: "owner", status: "accepted", deleted_at: DateTime.utc_now()}, action)
        refute Permissions.can?(nil, action)
      end
    end
  end

  describe "enforced by every write" do
    # actor => expected outcome per operation. :ok, :forbidden or :not_found.
    @matrix %{
      owner: %{read: :ok, create_task: :ok, edit_task: :ok, delete_task: :ok, rename: :ok, invite: :ok, change_role: :ok, remove_other: :ok, delete_list: :ok},
      admin: %{read: :ok, create_task: :ok, edit_task: :ok, delete_task: :ok, rename: :ok, invite: :ok, change_role: :ok, remove_other: :ok, delete_list: :forbidden},
      editor: %{read: :ok, create_task: :ok, edit_task: :ok, delete_task: :ok, rename: :ok, invite: :forbidden, change_role: :forbidden, remove_other: :forbidden, delete_list: :forbidden},
      commenter: %{read: :ok, create_task: :forbidden, edit_task: :forbidden, delete_task: :forbidden, rename: :forbidden, invite: :forbidden, change_role: :forbidden, remove_other: :forbidden, delete_list: :forbidden},
      viewer: %{read: :ok, create_task: :forbidden, edit_task: :forbidden, delete_task: :forbidden, rename: :forbidden, invite: :forbidden, change_role: :forbidden, remove_other: :forbidden, delete_list: :forbidden},
      # Invited: reads the list (the apps hide it until accepted), changes nothing.
      pending: %{read: :ok, create_task: :not_found, edit_task: :not_found, delete_task: :not_found, rename: :not_found, invite: :not_found, change_role: :not_found, remove_other: :not_found, delete_list: :not_found},
      stranger: %{read: :empty, create_task: :not_found, edit_task: :not_found, delete_task: :not_found, rename: :not_found, invite: :not_found, change_role: :not_found, remove_other: :not_found, delete_list: :not_found}
    }

    for {actor, expectations} <- @matrix, {op, expected} <- expectations do
      @actor actor
      @op op
      @expected expected
      test "#{actor} #{op} -> #{expected}" do
        world = world()
        assert outcome(@op, world, world.actors[@actor]) == @expected
      end
    end
  end

  test "members can leave; owners can't" do
    world = world()
    m = membership!(world.actors.viewer, world.list)
    assert {:ok, _} = Memberships.delete(world.actors.viewer, m.id, %{"revision" => m.revision})

    owner_m = membership!(world.actors.owner, world.list)
    assert {:error, :forbidden} = Memberships.delete(world.actors.owner, owner_m.id, %{"revision" => owner_m.revision})
  end

  test "resending unchanged fields in a whole-object update is allowed" do
    world = world()
    editor = world.actors.editor
    m = membership!(editor, world.list)

    # An editor's own membership, sent back whole with a new sidebar position.
    params = %{"revision" => m.revision, "role" => m.role, "status" => m.status, "can_invite" => m.can_invite, "sidebar_position" => "Zz"}
    assert {:ok, %{value: %{sidebar_position: "Zz"}}} = Wx.Memberships.update(editor, m.id, params)

    inbox = inbox!(world.actors.owner)
    assert {:ok, _} = Lists.update(world.actors.owner, inbox.id, %{"revision" => inbox.revision, "title" => inbox.title, "position" => "a0"})
  end

  test "only the invitee can accept" do
    world = world()
    invite = membership!(world.actors.pending, world.list)

    assert {:error, :forbidden} =
             Memberships.update(world.actors.owner, invite.id, %{"revision" => invite.revision, "status" => "accepted"})

    assert {:ok, _} =
             Memberships.update(world.actors.pending, invite.id, %{"revision" => invite.revision, "status" => "accepted"})
  end

  test "the Inbox can't be shared, renamed or deleted" do
    ann = user!("ann")
    bob = user!("bob")
    inbox = inbox!(ann)

    assert {:error, :forbidden} =
             Memberships.invite(ann, %{"id" => UUIDv7.generate(), "list_id" => inbox.id, "email" => bob.email})

    assert {:error, :forbidden} = Lists.update(ann, inbox.id, %{"revision" => inbox.revision, "title" => "Nope"})
    assert {:error, :forbidden} = Lists.delete(ann, inbox.id, %{"revision" => inbox.revision})
  end

  test "editors with can_invite can invite, but not as owner" do
    world = world()
    editor_m = membership!(world.actors.editor, world.list)
    {:ok, _} = Memberships.update(world.actors.owner, editor_m.id, %{"revision" => editor_m.revision, "can_invite" => true})
    newcomer = user!("newcomer")
    params = %{"id" => UUIDv7.generate(), "list_id" => world.list.id, "email" => newcomer.email}

    assert {:error, :forbidden} = Memberships.invite(world.actors.editor, Map.put(params, "role", "owner"))
    assert {:ok, _} = Memberships.invite(world.actors.editor, Map.put(params, "role", "viewer"))
  end

  test "editors with can_invite can't invite as admin" do
    world = world()
    editor_m = membership!(world.actors.editor, world.list)
    {:ok, _} = Memberships.update(world.actors.owner, editor_m.id, %{"revision" => editor_m.revision, "can_invite" => true})
    params = %{"id" => UUIDv7.generate(), "list_id" => world.list.id, "email" => user!("newcomer").email}
    assert {:error, :forbidden} = Memberships.invite(world.actors.editor, Map.put(params, "role", "admin"))
  end

  describe "admins" do
    test "invite as admin or less, never as owner" do
      world = world()
      admin = world.actors.admin
      invite = fn role -> Memberships.invite(admin, %{"id" => UUIDv7.generate(), "list_id" => world.list.id, "email" => user!("new").email, "role" => role}) end

      assert {:error, :forbidden} = invite.("owner")
      for role <- ~w(admin editor commenter viewer), do: assert({:ok, %{value: %{role: ^role}}} = invite.(role))
    end

    test "change anyone's role but an owner's, never to owner, and not their own" do
      world = world()
      admin = world.actors.admin
      set = fn who, role -> m = membership!(world.actors[who], world.list); Memberships.update(admin, m.id, %{"revision" => m.revision, "role" => role}) end

      assert {:ok, %{value: %{role: "admin"}}} = set.(:viewer, "admin")
      assert {:ok, %{value: %{role: "commenter"}}} = set.(:viewer, "commenter")
      assert {:ok, %{value: %{role: "viewer"}}} = set.(:editor, "viewer")
      assert {:error, :forbidden} = set.(:commenter, "owner")
      assert {:error, :forbidden} = set.(:owner, "editor")
      assert {:error, :forbidden} = set.(:admin, "editor")
      assert membership!(world.actors.owner, world.list).role == "owner"

      # Another admin is fair game; the owner can demote an admin.
      other = user!("otheradmin")
      share!(world.actors.owner, world.list, other, "admin")
      other_m = membership!(other, world.list)
      assert {:ok, %{value: %{role: "editor"}}} = Memberships.update(admin, other_m.id, %{"revision" => other_m.revision, "role" => "editor"})
      admin_m = membership!(admin, world.list)
      assert {:ok, %{value: %{role: "editor"}}} = Memberships.update(world.actors.owner, admin_m.id, %{"revision" => admin_m.revision, "role" => "editor"})
      # Now an editor: no more managing.
      viewer_m = membership!(world.actors.viewer, world.list)
      assert {:error, :forbidden} = Memberships.update(admin, viewer_m.id, %{"revision" => viewer_m.revision, "role" => "editor"})
    end

    test "remove anyone but the owner, and can leave; can't delete the list" do
      world = world()
      admin = world.actors.admin
      owner_m = membership!(world.actors.owner, world.list)
      assert {:error, :forbidden} = Memberships.delete(admin, owner_m.id, %{"revision" => owner_m.revision})

      editor_m = membership!(world.actors.editor, world.list)
      assert {:ok, _} = Memberships.delete(admin, editor_m.id, %{"revision" => editor_m.revision})
      refute Reads.readable_list?(world.actors.editor, world.list.id)

      list = reload(world.list)
      assert {:error, :forbidden} = Lists.delete(admin, list.id, %{"revision" => list.revision})

      admin_m = membership!(admin, world.list)
      assert {:ok, _} = Memberships.delete(admin, admin_m.id, %{"revision" => admin_m.revision})
    end

    test "delete other people's comments" do
      world = world()
      {:ok, %{value: comment}} =
        Wx.ListItems.create(world.actors.commenter, :comment, %{"id" => UUIDv7.generate(), "task_id" => world.task.id, "text" => "hi"})

      assert {:error, :forbidden} = Wx.ListItems.delete(world.actors.editor, :comment, comment.id, %{"revision" => comment.revision})
      assert {:ok, _} = Wx.ListItems.delete(world.actors.admin, :comment, comment.id, %{"revision" => comment.revision})
    end

    test "can't move the list into a shared folder (that changes who sees it: the owner's call)" do
      world = world()
      {:ok, %{value: folder}} = Wx.Folders.create_shared(world.actors.admin, %{"id" => UUIDv7.generate(), "title" => "Mine"})
      assert {:error, :forbidden} = Wx.Folders.move_list(world.actors.admin, world.list.id, %{"shared_folder_id" => folder.id})
    end

    test "inherit ownership before editors" do
      world = world()
      memberships = Repo.all(from m in ListMembership, where: m.list_id == ^world.list.id and is_nil(m.deleted_at))
      {:ok, heir} = Memberships.heir(memberships, world.actors.owner.id)
      assert heir.user_id == world.actors.admin.id
    end
  end

  test "moving a to-do needs write access to both lists" do
    world = world()
    elsewhere = list!(world.actors.viewer, "Viewer's own")
    task = reload(world.task)

    # The viewer owns the destination but can only view the source.
    assert {:error, :forbidden} =
             Tasks.update(world.actors.viewer, task.id, %{"revision" => task.revision, "list_id" => elsewhere.id})

    # The owner can write the source but can't see the destination.
    assert {:error, :not_found} =
             Tasks.update(world.actors.owner, task.id, %{"revision" => task.revision, "list_id" => elsewhere.id})
  end

  defp world do
    owner = user!("owner")
    list = list!(owner, "Shared")
    actors = %{owner: owner, stranger: user!("stranger")}

    actors =
      for role <- ~w(admin editor commenter viewer), into: actors do
        user = user!(role)
        share!(owner, list, user, role)
        {String.to_atom(role), user}
      end

    pending = user!("pending")
    {:ok, _} = Memberships.invite(owner, %{"id" => UUIDv7.generate(), "list_id" => list.id, "email" => pending.email})
    task = task!(owner, list, "Thing")

    %{list: reload(list), task: task, actors: Map.put(actors, :pending, pending)}
  end

  defp outcome(:read, world, actor) do
    if Reads.task_revisions(actor, world.list.id) == [], do: :empty, else: :ok
  end

  defp outcome(op, world, actor) do
    list = reload(world.list)
    task = reload(world.task)

    result =
      case op do
        :create_task ->
          Tasks.create(actor, %{"id" => UUIDv7.generate(), "list_id" => list.id, "title" => "New"})

        :edit_task ->
          Tasks.update(actor, task.id, %{"revision" => task.revision, "title" => "Edited"})

        :delete_task ->
          Tasks.delete(actor, task.id, %{"revision" => task.revision})

        :rename ->
          Lists.update(actor, list.id, %{"revision" => list.revision, "title" => "Renamed"})

        :invite ->
          Memberships.invite(actor, %{"id" => UUIDv7.generate(), "list_id" => list.id, "email" => user!("x").email})

        :change_role ->
          target = membership!(world.actors.viewer, list)
          target = if actor.id == world.actors.viewer.id, do: membership!(world.actors.commenter, list), else: target
          Memberships.update(actor, target.id, %{"revision" => target.revision, "role" => "editor"})

        :remove_other ->
          target = membership!(world.actors.commenter, list)
          target = if actor.id == world.actors.commenter.id, do: membership!(world.actors.viewer, list), else: target
          Memberships.delete(actor, target.id, %{"revision" => target.revision})

        :delete_list ->
          Lists.delete(actor, list.id, %{"revision" => list.revision})
      end

    case result do
      {:ok, _} -> :ok
      {:error, reason} when reason in [:forbidden, :not_found] -> reason
      other -> {:unexpected, other}
    end
  end
end
