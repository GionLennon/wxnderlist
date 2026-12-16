defmodule Wx.Sync.TreeTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Lists, Memberships, Tasks, UUIDv7}

  setup do
    ann = user!("ann")
    bob = user!("bob")
    shared = list!(ann, "Groceries")
    share!(ann, shared, bob)
    private = list!(ann, "Private")
    task = task!(ann, shared, "Oat milk")

    rows = %{
      ann: ann,
      bob: bob,
      ann_root: root!(ann),
      bob_root: root!(bob),
      shared: shared,
      private: private,
      ann_inbox: inbox!(ann),
      ann_shared_m: membership!(ann, shared),
      bob_shared_m: membership!(bob, shared),
      ann_private_m: membership!(ann, private),
      task: task
    }

    rows = Map.new(rows, fn {key, row} -> {key, reload(row)} end)
    watched = Map.values(rows)
    {:ok, Map.put(rows, :watched, watched)}
  end

  test "a new user gets a root, an Inbox and an owner membership at revision 1" do
    user = user!("cat")
    inbox = inbox!(user)
    membership = membership!(user, inbox)

    assert root!(user).revision == 1
    assert user.revision == 1
    assert inbox.revision == 1
    assert membership.role == "owner" and membership.status == "accepted"
  end

  test "creating a list bumps only its creator", c do
    assert_bumped(c.watched, [c.ann, c.ann_root], fn ->
      list!(c.ann, "New")
    end)
  end

  test "editing a task bumps the task, its list, every member's membership, user and root", c do
    expected = [c.task, c.shared, c.ann_shared_m, c.bob_shared_m, c.ann, c.bob, c.ann_root, c.bob_root]

    assert_bumped(c.watched, expected, fn ->
      {:ok, _} = Tasks.update(c.bob, c.task.id, %{"revision" => c.task.revision, "title" => "Almond milk"})
    end)
  end

  test "creating a task bumps the list chain but not other lists", c do
    expected = [c.shared, c.ann_shared_m, c.bob_shared_m, c.ann, c.bob, c.ann_root, c.bob_root]

    assert_bumped(c.watched, expected, fn ->
      task!(c.ann, c.shared, "Bread")
    end)
  end

  test "moving a task bumps the old and new list chains", c do
    expected = [
      c.task, c.shared, c.private, c.ann_shared_m, c.bob_shared_m, c.ann_private_m,
      c.ann, c.bob, c.ann_root, c.bob_root
    ]

    task =
      assert_bumped(c.watched, expected, fn ->
        {:ok, %{value: task}} =
          Tasks.update(c.ann, c.task.id, %{"revision" => c.task.revision, "list_id" => c.private.id})

        task
      end)

    assert task.id == c.task.id
    assert task.list_id == c.private.id
  end

  test "changing only your own sidebar position bumps only your membership chain", c do
    m = c.bob_shared_m

    assert_bumped(c.watched, [m, c.bob, c.bob_root], fn ->
      {:ok, _} = Memberships.update(c.bob, m.id, %{"revision" => m.revision, "sidebar_position" => "Zz"})
    end)
  end

  test "renaming a list bumps the list and every member chain", c do
    expected = [c.shared, c.ann_shared_m, c.bob_shared_m, c.ann, c.bob, c.ann_root, c.bob_root]

    assert_bumped(c.watched, expected, fn ->
      {:ok, _} = Lists.update(c.bob, c.shared.id, %{"revision" => c.shared.revision, "title" => "Food"})
    end)
  end

  test "inviting bumps the list's members and the invitee", c do
    cat = user!("cat")
    watched = [cat, root!(cat) | c.watched]
    expected = [c.private, c.ann_private_m, c.ann, c.ann_root, cat, root!(cat)]

    assert_bumped(watched, expected, fn ->
      {:ok, _} =
        Memberships.invite(c.ann, %{"id" => UUIDv7.generate(), "list_id" => c.private.id, "email" => cat.email})
    end)
  end

  test "removing a member bumps the removed member's chain too", c do
    m = c.bob_shared_m
    expected = [c.shared, c.ann_shared_m, m, c.ann, c.bob, c.ann_root, c.bob_root]

    assert_bumped(c.watched, expected, fn ->
      {:ok, _} = Memberships.delete(c.ann, m.id, %{"revision" => m.revision})
    end)
  end

  test "a stale write returns the current row and bumps nothing", c do
    {:ok, _} = Tasks.update(c.ann, c.task.id, %{"revision" => c.task.revision, "title" => "One"})
    watched = Enum.map(c.watched, &reload/1)

    assert_bumped(watched, [], fn ->
      assert {:error, {:conflict, current}} =
               Tasks.update(c.bob, c.task.id, %{"revision" => c.task.revision, "title" => "Two"})

      assert current.title == "One"
      assert current.revision == c.task.revision + 1
    end)
  end

  test "retrying a create with the same id returns the same row and bumps nothing", c do
    id = UUIDv7.generate()
    params = %{"id" => id, "list_id" => c.shared.id, "title" => "Eggs"}
    {:ok, %{value: first}} = Tasks.create(c.ann, params)
    watched = Enum.map(c.watched, &reload/1)

    assert_bumped(watched, [], fn ->
      {:ok, %{value: again}} = Tasks.create(c.ann, params)
      assert again.id == first.id
    end)

    assert {:error, :id_taken} = Tasks.create(c.bob, params)
  end

  test "completing sets who and when; uncompleting clears them", c do
    {:ok, %{value: done}} = Tasks.update(c.bob, c.task.id, %{"revision" => c.task.revision, "completed" => true})
    assert done.completed_by_id == c.bob.id
    assert done.completed_at

    {:ok, %{value: undone}} = Tasks.update(c.ann, done.id, %{"revision" => done.revision, "completed" => false})
    assert is_nil(undone.completed_by_id)
    assert is_nil(undone.completed_at)
  end

  test "assigning records who assigned; moving away from the assignee unassigns", c do
    {:ok, %{value: t}} = Tasks.update(c.ann, c.task.id, %{"revision" => c.task.revision, "assignee_id" => c.bob.id})
    assert t.assigned_by_id == c.ann.id

    {:ok, %{value: moved}} = Tasks.update(c.ann, t.id, %{"revision" => t.revision, "list_id" => c.private.id})
    assert is_nil(moved.assignee_id)
  end
end
