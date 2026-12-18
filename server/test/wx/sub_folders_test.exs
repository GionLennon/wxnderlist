defmodule Wx.SubFoldersTest do
  use Wx.DataCase, async: true

  import Ecto.Query
  import Wx.SyncHelpers
  alias Wx.{FolderMembership, Folders, Lists, Memberships, Repo, SubFolders, UUIDv7}
  alias Wx.Sync.Reads

  defp shared!(user, title \\ "Home") do
    {:ok, %{value: f}} = Folders.create_shared(user, %{"id" => UUIDv7.generate(), "title" => title})
    f
  end

  defp join!(owner, folder, invitee, role) do
    {:ok, %{value: m}} = Folders.invite(owner, %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => invitee.email, "role" => role})
    {:ok, _} = Folders.update_membership(invitee, m.id, %{"revision" => m.revision, "status" => "accepted"})
  end

  defp sub!(user, folder, title, parent \\ nil) do
    id = UUIDv7.generate()
    {:ok, _} = SubFolders.create(user, folder.id, %{"id" => id, "title" => title, "parent_id" => parent})
    id
  end

  defp private!(user, title, parent \\ nil) do
    {:ok, %{value: f}} = Folders.create_private(user, %{"id" => UUIDv7.generate(), "title" => title, "parent_id" => parent && parent.id})
    f
  end

  defp put!(user, list, folder) do
    m = membership!(user, list)
    {:ok, _} = Memberships.update(user, m.id, %{"revision" => m.revision, "private_folder_id" => folder.id})
    list
  end

  defp list_in!(user, folder, title, sub \\ nil) do
    {:ok, %{value: l}} = Lists.create(user, %{"id" => UUIDv7.generate(), "title" => title, "shared_folder_id" => folder.id, "subfolder_id" => sub})
    l
  end

  defp subs(folder), do: reload(folder).subfolders
  defp titles(folder), do: for({_, path} <- SubFolders.paths(subs(folder)), do: path)

  describe "subfolders of a shared folder" do
    test "nest three levels deep with the shared folder, not four" do
      ann = user!("ann")
      f = shared!(ann)
      a = sub!(ann, f, "A")
      b = sub!(ann, f, "B", a)
      assert titles(f) == ["A", "A › B"]
      assert {:error, {:invalid, _}} = SubFolders.create(ann, f.id, %{"id" => UUIDv7.generate(), "title" => "C", "parent_id" => b})

      # One that has a folder inside counts it too.
      x = sub!(ann, f, "X")
      _y = sub!(ann, f, "Y", x)
      assert {:error, {:invalid, _}} = SubFolders.update(ann, f.id, x, %{"parent_id" => a})
      assert {:error, {:invalid, _}} = SubFolders.update(ann, f.id, a, %{"parent_id" => b})
      assert {:error, :not_found} = SubFolders.update(ann, f.id, a, %{"parent_id" => UUIDv7.generate()})
    end

    test "editors change them, commenters and strangers don't" do
      [ann, bob, cat, dan] = Enum.map(~w(ann bob cat dan), &user!/1)
      f = shared!(ann)
      join!(ann, f, bob, "editor")
      join!(ann, f, cat, "commenter")
      id = sub!(bob, f, "Kitchen")

      for {who, why} <- [{cat, :forbidden}, {dan, :not_found}] do
        for result <- [
              SubFolders.create(who, f.id, %{"id" => UUIDv7.generate(), "title" => "No"}),
              SubFolders.update(who, f.id, id, %{"title" => "No"}),
              SubFolders.delete(who, f.id, id)
            ],
            do: assert(result == {:error, why})
      end

      assert titles(f) == ["Kitchen"]
    end

    test "every member hears about a change" do
      [ann, bob] = Enum.map(~w(ann bob), &user!/1)
      f = shared!(ann)
      join!(ann, f, bob, "viewer")
      before = reload(f).revision
      {:ok, %{users: users, value: value}} = SubFolders.create(ann, f.id, %{"id" => UUIDv7.generate(), "title" => "Kitchen"})
      assert Enum.sort(users) == Enum.sort([ann.id, bob.id])
      assert value.revision == before + 1
    end

    test "a create sent again changes nothing; a bad name or colour is refused" do
      ann = user!("ann")
      f = shared!(ann)
      id = sub!(ann, f, "Kitchen")
      revision = reload(f).revision
      assert {:ok, _} = SubFolders.create(ann, f.id, %{"id" => id, "title" => "Kitchen"})
      assert reload(f).revision == revision
      assert {:error, {:invalid, _}} = SubFolders.update(ann, f.id, id, %{"title" => ""})
      assert {:error, {:invalid, _}} = SubFolders.update(ann, f.id, id, %{"color" => "no such colour"})
    end

    test "deleting one moves its lists and subfolders up a level" do
      ann = user!("ann")
      f = shared!(ann)
      a = sub!(ann, f, "A")
      _b = sub!(ann, f, "B", a)
      list = list_in!(ann, f, "Groceries", a)
      assert list.subfolder_id == a
      {:ok, _} = SubFolders.delete(ann, f.id, a)
      assert titles(f) == ["B"]
      assert %{subfolder_id: nil, deleted_at: nil} = reload(list)
    end

    test "an ordinary edit of the shared folder can't write them" do
      ann = user!("ann")
      f = shared!(ann)
      sub!(ann, f, "A")
      f = reload(f)
      {:ok, _} = Folders.update_shared(ann, f.id, %{"revision" => f.revision, "title" => "House", "subfolders" => []})
      assert titles(f) == ["A"]
    end
  end

  describe "a list's subfolder" do
    test "is one of its own shared folder's, anything else is none" do
      ann = user!("ann")
      {f, g} = {shared!(ann), shared!(ann, "Other")}
      {a, other} = {sub!(ann, f, "A"), sub!(ann, g, "B")}
      list = list_in!(ann, f, "Groceries")

      {:ok, %{value: list}} = Lists.update(ann, list.id, %{"revision" => list.revision, "subfolder_id" => a})
      assert list.subfolder_id == a
      {:ok, %{value: list}} = Lists.update(ann, list.id, %{"revision" => list.revision, "subfolder_id" => other})
      assert list.subfolder_id == nil

      private = list!(ann, "Mine")
      {:ok, %{value: private}} = Lists.update(ann, private.id, %{"revision" => private.revision, "subfolder_id" => a})
      assert private.subfolder_id == nil
    end

    test "is set when a list moves in, and forgotten when it moves out" do
      ann = user!("ann")
      f = shared!(ann)
      a = sub!(ann, f, "A")
      list = list!(ann, "Groceries")
      {:ok, _} = Folders.move_list(ann, list.id, %{"shared_folder_id" => f.id, "subfolder_id" => a})
      assert reload(list).subfolder_id == a
      {:ok, _} = Folders.move_list(ann, list.id, %{"shared_folder_id" => nil})
      assert reload(list).subfolder_id == nil
    end
  end

  describe "sharing a private folder" do
    test "takes the folders inside it along, with their lists" do
      [ann, bob] = Enum.map(~w(ann bob), &user!/1)
      home = private!(ann, "Home")
      kitchen = private!(ann, "Kitchen", home)
      recipes = private!(ann, "Recipes", kitchen)
      other = private!(ann, "Other")
      top = put!(ann, list!(ann, "Chores"), home)
      deep = put!(ann, list!(ann, "Soups"), recipes)

      {:ok, %{value: %{shared_folder: f, skipped: []}}} = Folders.share_private(ann, home.id, %{})
      assert titles(f) == ["Kitchen", "Kitchen › Recipes"]
      assert %{shared_folder_id: id, subfolder_id: nil} = reload(top)
      assert id == f.id
      assert reload(deep).subfolder_id == recipes.id
      for p <- [home, kitchen, recipes], do: assert(%{deleted_at: %DateTime{}, parent_id: nil} = reload(p))
      refute reload(other).deleted_at

      # Whoever joins the folder sees every list in it.
      join!(ann, f, bob, "viewer")
      assert Reads.readable_list?(bob, deep.id)
    end

    test "leaves out a list someone else owns, from a folder inside too" do
      [ann, bob] = Enum.map(~w(ann bob), &user!/1)
      home = private!(ann, "Home")
      kitchen = private!(ann, "Kitchen", home)
      theirs = list!(bob, "Bob's")
      share!(bob, theirs, ann)
      put!(ann, theirs, kitchen)

      {:ok, %{value: %{skipped: skipped}}} = Folders.share_private(ann, home.id, %{})
      assert skipped == [theirs.id]
      assert membership!(ann, theirs).private_folder_id == nil
      assert reload(theirs).shared_folder_id == nil
    end

    test "into a shared folder that's there, in one of its subfolders" do
      [ann, bob] = Enum.map(~w(ann bob), &user!/1)
      f = shared!(ann)
      join!(ann, f, bob, "editor")
      a = sub!(ann, f, "A")
      list_in!(ann, f, "First")
      trips = private!(ann, "Trips")
      list = put!(ann, list!(ann, "Packing"), trips)

      refute Reads.readable_list?(bob, list.id)
      {:ok, %{value: %{shared_folder: into}, users: users}} = Folders.share_private(ann, trips.id, %{"into" => f.id, "parent_id" => a})
      assert into.id == f.id
      assert bob.id in users
      assert titles(f) == ["A", "A › Trips"]
      assert reload(list).subfolder_id == trips.id
      assert Reads.readable_list?(bob, list.id)
      assert Repo.aggregate(from(m in FolderMembership, where: m.user_id == ^ann.id and is_nil(m.deleted_at)), :count) == 1
    end

    test "not into one where you can't add lists, and not too deep" do
      [ann, bob] = Enum.map(~w(ann bob), &user!/1)
      f = shared!(ann)
      trips = private!(bob, "Trips")
      _inside = private!(bob, "Rome", trips)
      assert {:error, :not_found} = Folders.share_private(bob, trips.id, %{"into" => f.id})
      join!(ann, f, bob, "commenter")
      assert {:error, :forbidden} = Folders.share_private(bob, trips.id, %{"into" => f.id})

      g = shared!(bob, "Bob's")
      a = sub!(bob, g, "A")
      assert {:error, {:invalid, _}} = Folders.share_private(bob, trips.id, %{"into" => g.id, "parent_id" => a})
      assert {:ok, _} = Folders.share_private(bob, trips.id, %{"into" => g.id})
    end

    test "someone else's private folder isn't found" do
      [ann, bob] = Enum.map(~w(ann bob), &user!/1)
      home = private!(ann, "Home")
      assert {:error, :not_found} = Folders.share_private(bob, home.id, %{})
      assert {:error, :not_found} = SubFolders.share_change(bob, home.id)
    end

    test "the confirmation says what goes along, what stays and whose access changes" do
      [ann, bob, cat] = Enum.map(~w(ann bob cat), &user!/1)
      f = shared!(ann)
      join!(ann, f, bob, "viewer")
      home = private!(ann, "House")
      kitchen = private!(ann, "Kitchen", home)
      mine = put!(ann, list!(ann, "Groceries"), kitchen)
      share!(ann, mine, cat)
      theirs = list!(cat, "Cat's")
      share!(cat, theirs, ann)
      put!(ann, theirs, home)

      assert {:ok, change} = SubFolders.share_change(ann, home.id, f.id)
      assert %{folders: ["Kitchen"], lists: ["Groceries"], skipped: ["Cat's"]} = change
      assert Enum.map(change.gains, & &1.id) == [bob.id]
      assert Enum.map(change.loses, & &1.id) == [cat.id]

      g = shared!(cat, "Cat's folder")
      assert {:error, :not_found} = SubFolders.share_change(ann, home.id, g.id)
    end
  end

  test "through the API: the folder and the list carry them" do
    ann = user!("ann")
    f = shared!(ann)
    id = UUIDv7.generate()
    call = fn method, path, params -> Wx.Api.Router.call(method, path, params, ann) end

    assert {:ok, %{object: %{subfolders: [%{"id" => ^id, "title" => "Kitchen"}]}}} = call.("POST", "shared_folders/#{f.id}/subfolders", %{"id" => id, "title" => "Kitchen"})
    assert {:ok, %{object: %{subfolder_id: ^id}}} = call.("POST", "lists", %{"id" => UUIDv7.generate(), "title" => "Soups", "shared_folder_id" => f.id, "subfolder_id" => id})
    assert {:ok, %{object: %{subfolders: [%{"title" => "Galley"}]}}} = call.("PUT", "shared_folders/#{f.id}/subfolders/#{id}", %{"title" => "Galley"})
    assert {:ok, %{object: %{subfolders: []}, changes: [_, %{subfolder_id: nil}]}} = call.("DELETE", "shared_folders/#{f.id}/subfolders/#{id}", %{})
  end
end
