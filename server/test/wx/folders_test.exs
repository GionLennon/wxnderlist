defmodule Wx.FoldersTest do
  use Wx.DataCase, async: true

  import Ecto.Query
  import Wx.SyncHelpers
  alias Wx.{FolderMembership, Folders, ListMembership, Memberships, Repo, Tasks, UUIDv7}
  alias Wx.Sync.Reads

  defp shared_folder!(user, title \\ "Home") do
    {:ok, %{value: folder}} = Folders.create_shared(user, %{"id" => UUIDv7.generate(), "title" => title})
    folder
  end

  defp folder_membership!(user, folder) do
    FolderMembership
    |> where([m], m.user_id == ^user.id and m.shared_folder_id == ^folder.id and is_nil(m.deleted_at))
    |> Repo.one!()
  end

  defp share_folder!(owner, folder, invitee, role \\ "editor") do
    {:ok, %{value: m}} =
      Folders.invite(owner, %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => invitee.email, "role" => role})

    {:ok, %{value: m}} = Folders.update_membership(invitee, m.id, %{"revision" => m.revision, "status" => "accepted"})
    m
  end

  defp list_in!(user, folder, title) do
    {:ok, %{value: list}} =
      Wx.Lists.create(user, %{"id" => UUIDv7.generate(), "title" => title, "shared_folder_id" => folder.id})

    list
  end

  defp move!(user, list, folder) do
    Folders.move_list(user, list.id, %{"shared_folder_id" => folder && folder.id})
  end

  defp can_read?(user, list), do: Reads.readable_list?(user, list.id)

  describe "shared folders" do
    test "members of a folder can read and write every list in it" do
      ann = user!("ann")
      bob = user!("bob")
      folder = shared_folder!(ann)
      share_folder!(ann, folder, bob)
      list = list_in!(ann, folder, "Groceries")

      assert can_read?(bob, list)
      assert {:ok, _} = Tasks.create(bob, %{"id" => UUIDv7.generate(), "list_id" => list.id, "title" => "Milk"})
      assert [%{title: "Groceries"}] = Reads.lists_in_folder(bob, folder.id)
      assert [_ann, _bob] = Reads.memberships_for_folder(bob, folder.id)
    end

    test "a to-do edit bumps the list, the folder and every folder member's chain" do
      ann = user!("ann")
      bob = user!("bob")
      folder = shared_folder!(ann)
      share_folder!(ann, folder, bob)
      list = list_in!(ann, folder, "Groceries")
      task = task!(ann, list, "Milk")
      other = list!(ann, "Other")

      watched =
        Enum.map(
          [task, list, folder, other, folder_membership!(ann, folder), folder_membership!(bob, folder), membership!(ann, other), ann, bob, root!(ann), root!(bob)],
          &reload/1
        )

      [task, list, folder, _other, ann_fm, bob_fm, _ann_other_m, ann, bob, ann_root, bob_root] = watched

      assert_bumped(watched, [task, list, folder, ann_fm, bob_fm, ann, bob, ann_root, bob_root], fn ->
        {:ok, _} = Tasks.update(bob, task.id, %{"revision" => task.revision, "title" => "Oat milk"})
      end)
    end

    test "a list in a shared folder can't have list memberships" do
      ann = user!("ann")
      bob = user!("bob")
      folder = shared_folder!(ann)
      list = list_in!(ann, folder, "Groceries")

      assert {:error, :forbidden} =
               Memberships.invite(ann, %{"id" => UUIDv7.generate(), "list_id" => list.id, "email" => bob.email})

      # Even bypassing the context, the database refuses.
      assert_raise Postgrex.Error, ~r/shared folder/, fn ->
        Repo.insert!(%ListMembership{
          id: UUIDv7.generate(),
          user_id: bob.id,
          list_id: list.id,
          role: "editor",
          status: "accepted",
          sidebar_position: "a0"
        })
      end
    end

    test "removing someone from a folder removes their access to its lists" do
      ann = user!("ann")
      bob = user!("bob")
      folder = shared_folder!(ann)
      m = share_folder!(ann, folder, bob)
      list = list_in!(ann, folder, "Groceries")
      assert can_read?(bob, list)

      {:ok, _} = Folders.delete_membership(ann, m.id, %{"revision" => reload(m).revision})
      refute can_read?(bob, list)
      assert Reads.lists_in_folder(bob, folder.id) == []
    end

    test "only owners delete a folder, and its lists go with it" do
      ann = user!("ann")
      bob = user!("bob")
      folder = shared_folder!(ann)
      share_folder!(ann, folder, bob)
      list = list_in!(ann, folder, "Groceries")
      folder = reload(folder)

      assert {:error, :forbidden} = Folders.delete_shared(bob, folder.id, %{"revision" => folder.revision})
      assert {:ok, _} = Folders.delete_shared(ann, folder.id, %{"revision" => folder.revision})
      assert reload(list).deleted_at
      refute can_read?(ann, list)
    end

    test "admins invite (as admin or less), change and remove anyone but the owner, and can't delete the folder" do
      ann = user!("ann")
      ada = user!("ada")
      bob = user!("bob")
      folder = shared_folder!(ann)
      share_folder!(ann, folder, ada, "admin")
      list = list_in!(ann, folder, "Groceries")
      invite = fn role, who -> Folders.invite(ada, %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => who.email, "role" => role}) end

      assert {:error, :forbidden} = invite.("owner", bob)
      assert {:ok, %{value: %{role: "admin"}}} = invite.("admin", bob)
      bob_m = folder_membership!(bob, folder)
      {:ok, %{value: bob_m}} = Folders.update_membership(bob, bob_m.id, %{"revision" => bob_m.revision, "status" => "accepted"})
      assert can_read?(bob, list)

      assert {:error, :forbidden} = Folders.update_membership(ada, bob_m.id, %{"revision" => bob_m.revision, "role" => "owner"})
      assert {:ok, %{value: bob_m}} = Folders.update_membership(ada, bob_m.id, %{"revision" => bob_m.revision, "role" => "viewer"})
      assert {:error, :forbidden} = Tasks.create(bob, %{"id" => UUIDv7.generate(), "list_id" => list.id, "title" => "Milk"})

      ann_m = folder_membership!(ann, folder)
      assert {:error, :forbidden} = Folders.update_membership(ada, ann_m.id, %{"revision" => ann_m.revision, "role" => "editor"})
      assert {:error, :forbidden} = Folders.delete_membership(ada, ann_m.id, %{"revision" => ann_m.revision})
      assert {:ok, _} = Folders.delete_membership(ada, bob_m.id, %{"revision" => bob_m.revision})
      refute can_read?(bob, list)

      folder = reload(folder)
      assert {:error, :forbidden} = Folders.delete_shared(ada, folder.id, %{"revision" => folder.revision})
      assert {:ok, _} = Tasks.create(ada, %{"id" => UUIDv7.generate(), "list_id" => list.id, "title" => "Eggs"})
    end
  end

  describe "moving lists" do
    setup do
      ann = user!("ann")
      bob = user!("bob")
      cat = user!("cat")
      folder = shared_folder!(ann)
      share_folder!(ann, folder, cat)
      list = list!(ann, "Trip")
      share!(ann, list, bob)
      {:ok, ann: ann, bob: bob, cat: cat, folder: reload(folder), list: reload(list)}
    end

    test "a deleted list in a shared folder: its notes are gone for the folder's members too", c do
      {:ok, %{value: moved}} = move!(c.ann, c.list, c.folder)
      {:ok, note} = Wx.Notes.add(c.ann, task!(c.ann, moved, "Pack").id, "passport")
      assert [_] = Wx.ListItems.by_ids(c.cat, :note, [note.id])

      {:ok, _} = Wx.Lists.delete(c.ann, moved.id, %{"revision" => reload(moved).revision})
      assert [] = Wx.ListItems.by_ids(c.cat, :note, [note.id])
      refute Wx.Sync.Reads.readable_list?(c.cat, moved.id)
    end

    test "the preview only works for a folder you're in (no peeking at strangers' members)", c do
      eve = user!("eve")
      evelist = list!(eve, "Mine")
      assert {:error, :not_found} = Folders.access_change(eve, evelist.id, c.folder.id)
      assert {:error, :not_found} = Folders.access_change(eve, evelist.id, "not-a-uuid")
      assert {:ok, _} = Folders.access_change(eve, evelist.id, nil)
    end

    test "into a folder: list members lose access, folder members gain it", c do
      assert {:ok, %{gains: gains, loses: loses}} = Folders.access_change(c.ann, c.list.id, c.folder.id)
      assert Enum.map(gains, & &1.id) == [c.cat.id]
      assert Enum.map(loses, & &1.id) == [c.bob.id]

      assert {:ok, %{value: moved}} = move!(c.ann, c.list, c.folder)
      assert moved.shared_folder_id == c.folder.id
      refute can_read?(c.bob, c.list)
      assert can_read?(c.cat, c.list)
      assert can_read?(c.ann, c.list)
      assert Repo.all(where(ListMembership, [m], m.list_id == ^c.list.id and is_nil(m.deleted_at))) == []
    end

    test "into a folder needs ownership of the list and editor rights in the folder", c do
      # Bob is an editor of the list, not its owner.
      share_folder!(c.ann, c.folder, c.bob)
      assert {:error, :forbidden} = move!(c.bob, c.list, c.folder)

      # Ann owns the list but is only a viewer of Dee's folder.
      dee = user!("dee")
      dees = shared_folder!(dee, "Dee's")
      share_folder!(dee, dees, c.ann, "viewer")
      assert {:error, :forbidden} = move!(c.ann, c.list, dees)
    end

    test "out of a folder: the list becomes private to whoever moved it", c do
      {:ok, _} = move!(c.ann, c.list, c.folder)
      assert {:ok, %{value: moved, changes: changes}} = move!(c.cat, reload(c.list), nil)

      assert moved.shared_folder_id == nil
      assert Enum.any?(changes, &match?(%ListMembership{user_id: id, role: "owner"} when id == c.cat.id, &1))
      assert can_read?(c.cat, c.list)
      refute can_read?(c.ann, c.list)
    end

    test "between folders", c do
      other = shared_folder!(c.ann, "Work")
      {:ok, _} = move!(c.ann, c.list, c.folder)
      assert {:ok, %{value: %{shared_folder_id: id}}} = move!(c.ann, reload(c.list), other)
      assert id == other.id
      refute can_read?(c.cat, c.list)
    end

    test "the Inbox never moves", c do
      assert {:error, :forbidden} = move!(c.ann, inbox!(c.ann), c.folder)
    end
  end

  describe "private folders" do
    test "group your lists; deleting the folder ungroups them" do
      ann = user!("ann")
      {:ok, %{value: pf}} = Folders.create_private(ann, %{"id" => UUIDv7.generate(), "title" => "Home"})
      list = list!(ann, "Groceries")
      m = membership!(ann, list)

      {:ok, %{value: m}} = Memberships.update(ann, m.id, %{"revision" => m.revision, "private_folder_id" => pf.id})
      assert m.private_folder_id == pf.id

      {:ok, _} = Folders.delete_private(ann, pf.id, %{"revision" => reload(pf).revision})
      assert reload(m).private_folder_id == nil
    end

    test "you can't put a list in someone else's private folder" do
      ann = user!("ann")
      bob = user!("bob")
      {:ok, %{value: pf}} = Folders.create_private(bob, %{"id" => UUIDv7.generate(), "title" => "Bob's"})
      m = membership!(ann, list!(ann, "Groceries"))

      assert {:error, :forbidden} =
               Memberships.update(ann, m.id, %{"revision" => m.revision, "private_folder_id" => pf.id})
    end

    test "sharing moves in the lists you own and leaves out the rest" do
      ann = user!("ann")
      bob = user!("bob")
      {:ok, %{value: pf}} = Folders.create_private(ann, %{"id" => UUIDv7.generate(), "title" => "Home"})
      mine = list!(ann, "Mine")
      theirs = list!(bob, "Theirs")
      share!(bob, theirs, ann)

      for list <- [mine, theirs] do
        m = membership!(ann, list)
        {:ok, _} = Memberships.update(ann, m.id, %{"revision" => m.revision, "private_folder_id" => pf.id})
      end

      assert {:ok, %{value: %{shared_folder: folder, skipped: skipped}}} = Folders.share_private(ann, pf.id, %{})
      assert skipped == [theirs.id]
      assert reload(mine).shared_folder_id == folder.id
      assert reload(theirs).shared_folder_id == nil
      assert reload(pf).deleted_at
      assert membership!(ann, theirs).private_folder_id == nil
      assert folder_membership!(ann, folder).role == "owner"
    end
  end

  defp private_folder!(user, title, parent \\ nil) do
    params = %{"id" => UUIDv7.generate(), "title" => title}
    params = if parent, do: Map.put(params, "parent_id", parent.id), else: params
    {:ok, %{value: folder}} = Folders.create_private(user, params)
    folder
  end

  describe "private folders inside private folders" do
    test "a folder inside another hangs under it in the sidebar" do
      ann = user!("ann")
      home = private_folder!(ann, "Home")
      kitchen = private_folder!(ann, "Kitchen", home)
      assert kitchen.parent_id == home.id

      sidebar = Wx.Web.sidebar(ann)
      assert [{:private_folder, %{id: home_id}, _}] = sidebar.items
      assert home_id == home.id
      assert [{:private_folder, %{id: kitchen_id}, _}] = sidebar.subfolders[home.id]
      assert kitchen_id == kitchen.id
    end

    test "a folder can't go inside itself or inside a folder of its own" do
      ann = user!("ann")
      home = private_folder!(ann, "Home")
      kitchen = private_folder!(ann, "Kitchen", home)

      assert {:error, {:invalid, _}} = Folders.update_private(ann, home.id, %{"revision" => home.revision, "parent_id" => home.id})
      assert {:error, {:invalid, _}} = Folders.update_private(ann, home.id, %{"revision" => home.revision, "parent_id" => kitchen.id})
    end

    test "folders go three levels deep, not four" do
      ann = user!("ann")
      a = private_folder!(ann, "A")
      b = private_folder!(ann, "B", a)
      c = private_folder!(ann, "C", b)

      assert {:error, {:invalid, _}} = Folders.create_private(ann, %{"id" => UUIDv7.generate(), "title" => "D", "parent_id" => c.id})
      # Moving a folder that has folders inside counts them too.
      x = private_folder!(ann, "X")
      y = private_folder!(ann, "Y", x)
      _z = private_folder!(ann, "Z", y)
      assert {:error, {:invalid, _}} = Folders.update_private(ann, x.id, %{"revision" => x.revision, "parent_id" => c.id})
    end

    test "someone else's folder can't be a parent" do
      ann = user!("ann")
      bob = user!("bob")
      theirs = private_folder!(bob, "Bob's")

      assert {:error, :not_found} = Folders.create_private(ann, %{"id" => UUIDv7.generate(), "title" => "Mine", "parent_id" => theirs.id})
    end

    test "moving a folder back to the top level" do
      ann = user!("ann")
      home = private_folder!(ann, "Home")
      kitchen = private_folder!(ann, "Kitchen", home)

      assert {:ok, %{value: moved}} = Folders.update_private(ann, kitchen.id, %{"revision" => kitchen.revision, "parent_id" => nil})
      assert moved.parent_id == nil
      assert Wx.Web.sidebar(ann).subfolders == %{}
    end

    test "deleting a folder moves the folders in it up one level" do
      ann = user!("ann")
      a = private_folder!(ann, "A")
      b = private_folder!(ann, "B", a)
      c = private_folder!(ann, "C", b)

      assert {:ok, _} = Folders.delete_private(ann, b.id, %{"revision" => b.revision})
      assert Repo.get!(Wx.PrivateFolder, c.id).parent_id == a.id
      assert [{:private_folder, %{id: c_id}, _}] = Wx.Web.sidebar(ann).subfolders[a.id]
      assert c_id == c.id
    end

    test "a deleted folder points at no parent, so the sweeper can remove it in any order" do
      ann = user!("ann")
      a = private_folder!(ann, "A")
      b = private_folder!(ann, "B", a)

      assert {:ok, _} = Folders.delete_private(ann, b.id, %{"revision" => b.revision})
      assert %{deleted_at: %DateTime{}, parent_id: nil} = Repo.get!(Wx.PrivateFolder, b.id)
    end

    test "deleting an account with folders inside folders leaves none behind" do
      ann = user!("ann")
      a = private_folder!(ann, "A")
      b = private_folder!(ann, "B", a)
      c = private_folder!(ann, "C", b)

      :ok = Wx.Accounts.delete_account(ann)
      assert Enum.all?([a, b, c], &(Repo.get!(Wx.PrivateFolder, &1.id).deleted_at != nil))
    end

    test "the list's folder choices include folders inside folders" do
      ann = user!("ann")
      home = private_folder!(ann, "Home")
      _kitchen = private_folder!(ann, "Kitchen", home)

      assert [{_, "Home", _}, {_, "Home › Kitchen", _}] = WxWeb.AppLive.private_folder_choices(Wx.Web.sidebar(ann))
    end
  end
end
