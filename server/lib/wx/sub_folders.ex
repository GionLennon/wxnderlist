defmodule Wx.SubFolders do
  @moduledoc """
  Folders inside a shared folder.

  They group its lists and grant nothing: whoever is in the shared folder sees
  every list in it, whichever subfolder it's in. So they aren't rows of their own.
  The shared folder carries them in `subfolders`, in order, each a map with `id`,
  `title`, `parent_id` (nil: right inside the shared folder), `icon` and `color`;
  a list says which one it's in with `subfolder_id` (one that's gone counts as none).

  Rules:

    * Anyone who can add lists to the shared folder can change its subfolders.
    * At most three levels, counting the shared folder itself.
    * Deleting one keeps its lists and subfolders: they move up one level.
    * Sharing a private folder takes the folders inside it along, with the lists
      its owner owns. `into` puts it in a shared folder that's already there.

  Each change is one call that locks the shared folder, so two people changing it
  at once don't lose each other's changes. The apps need the server for them.
  """

  import Ecto.Query

  alias Wx.{FolderMembership, Folders, FractionalIndex, ListMembership, Lists, Permissions, PrivateFolder, Repo, SharedFolder, User}
  alias Wx.Sync.{Params, Result, Tree}

  # As deep as private folders go (Wx.Folders). The shared folder is level one.
  @max_depth 3

  # ── The tree (plain functions on a folder's `subfolders`) ────────────────

  @doc "`id` and the subfolders above it, nearest first (stops on a loop). [] for nil or one that's gone."
  def ancestors(subs, id), do: climb(Map.new(subs, &{&1["id"], &1}), id, [])

  defp climb(by_id, id, acc) do
    if is_nil(by_id[id]) or id in acc, do: Enum.reverse(acc), else: climb(by_id, by_id[id]["parent_id"], [id | acc])
  end

  @doc "The subfolders right inside `parent_id` (nil: right inside the shared folder), in order. One whose parent is gone sits at the top."
  def children(subs, parent_id) do
    ids = MapSet.new(subs, & &1["id"])
    Enum.filter(subs, fn s -> if(MapSet.member?(ids, s["parent_id"]), do: s["parent_id"], else: nil) == parent_id end)
  end

  @doc "Levels in `id` and the subfolders inside it (1: none inside)."
  def height(subs, id), do: 1 + Enum.max([0 | Enum.map(children(subs, id), &height(subs, &1["id"]))])

  @doc "`id` if it's one of them, else nil."
  def known(subs, id), do: if(id && Enum.any?(subs, &(&1["id"] == id)), do: id)

  @doc "Every subfolder as `{id, \"Kitchen › Recipes\"}`, parents first."
  def paths(subs, parent_id \\ nil, above \\ []) do
    Enum.flat_map(children(subs, parent_id), fn s ->
      path = above ++ [s["title"]]
      [{s["id"], Enum.join(path, " › ")} | paths(subs, s["id"], path)]
    end)
  end

  @doc "Where subfolder `id` (nil: a new one) may go, as `{id, path}`: not into itself, and not too deep."
  def targets(subs, id) do
    own = if id, do: height(subs, id), else: 1
    Enum.filter(paths(subs), fn {to, _} -> fits?(subs, to, own) and (is_nil(id) or id not in ancestors(subs, to)) end)
  end

  @doc "Whether something `height` levels tall fits inside `parent_id` (the shared folder is a level too)."
  def fits?(subs, parent_id, height), do: 1 + length(ancestors(subs, parent_id)) + height <= @max_depth

  defp check_parent(_subs, _id, nil, _height), do: :ok

  defp check_parent(subs, id, parent_id, height) do
    cond do
      is_nil(known(subs, parent_id)) -> {:error, :not_found}
      id != nil and id in ancestors(subs, parent_id) -> {:error, {:invalid, "a folder can't go inside itself"}}
      not fits?(subs, parent_id, height) -> too_deep()
      true -> :ok
    end
  end

  defp too_deep, do: {:error, {:invalid, "folders go #{@max_depth} levels deep at most"}}

  # ── Writes ───────────────────────────────────────────────────────────────

  @doc "A new subfolder, last in `parent_id` (nil: right inside the shared folder)."
  def create(%User{} = user, folder_id, params) do
    with {:ok, id} <- Params.id(params) do
      change(user, folder_id, fn folder ->
        subs = folder.subfolders
        parent = blank(params["parent_id"])

        with nil <- Enum.find(subs, &(&1["id"] == id)),
             :ok <- Wx.Limits.check(:subfolders_per_folder, length(subs), "This folder has too many folders"),
             :ok <- check_parent(subs, nil, parent, 1),
             {:ok, sub} <- fields(%{"id" => id, "title" => nil, "parent_id" => parent, "icon" => nil, "color" => nil}, params) do
          {:ok, subs ++ [sub], []}
        else
          # A create sent again after a dropped answer.
          %{"id" => ^id} -> :unchanged
          error -> error
        end
      end)
    end
  end

  @doc "Renames a subfolder, changes its icon or colour, or moves it (`parent_id`; nil: right inside the shared folder), last where it lands."
  def update(%User{} = user, folder_id, id, params) do
    change(user, folder_id, fn folder ->
      subs = folder.subfolders

      with %{} = sub <- Enum.find(subs, &(&1["id"] == id)) || {:error, :not_found},
           parent = if(Map.has_key?(params, "parent_id"), do: blank(params["parent_id"]), else: sub["parent_id"]),
           moved? = parent != sub["parent_id"],
           :ok <- if(moved?, do: check_parent(subs, id, parent, height(subs, id)), else: :ok),
           {:ok, new} <- fields(Map.put(sub, "parent_id", parent), params) do
        cond do
          new == sub -> :unchanged
          moved? -> {:ok, Enum.reject(subs, &(&1["id"] == id)) ++ [new], []}
          true -> {:ok, Enum.map(subs, &if(&1["id"] == id, do: new, else: &1)), []}
        end
      end
    end)
  end

  @doc "Deletes a subfolder. Its lists and subfolders move up one level."
  def delete(%User{} = user, folder_id, id) do
    inside = if Wx.UUIDv7.valid?(folder_id) and Wx.UUIDv7.valid?(id), do: list_ids(folder_id, id), else: []

    change(
      user,
      folder_id,
      fn folder ->
        case Enum.find(folder.subfolders, &(&1["id"] == id)) do
          nil ->
            {:error, :not_found}

          sub ->
            up = known(folder.subfolders, sub["parent_id"])
            left = for s <- folder.subfolders, s["id"] != id, do: if(s["parent_id"] == id, do: %{s | "parent_id" => up}, else: s)
            {:ok, left, [{id, up}]}
        end
      end,
      inside
    )
  end

  defp list_ids(folder_id, sub_id),
    do: Repo.all(from l in Wx.List, where: l.shared_folder_id == ^folder_id and l.subfolder_id == ^sub_id and is_nil(l.deleted_at), select: l.id)

  # One change to a shared folder's subfolders: `fun` gets the locked folder and answers with the
  # new ones and the lists to move ([{from, to}]). `list_ids`: the lists it may move, locked first.
  # (A list that comes into a deleted subfolder meanwhile shows right inside the folder: `known/2`.)
  defp change(user, folder_id, fun, list_ids \\ []) do
    Result.transact(fn ->
      lists = list_ids |> Tree.lock_lists() |> Enum.filter(&(&1.shared_folder_id == folder_id and is_nil(&1.deleted_at)))

      with {:ok, folder} <- locked_folder(folder_id),
           memberships = Tree.lock_access([], folder_ids: [folder_id]).folder_memberships,
           :ok <- Lists.authorize(Permissions.membership_for(memberships, user.id), :write_tasks),
           {:ok, subs, moves} <- fun.(folder) do
        Repo.update_all(where(SharedFolder, id: ^folder_id), set: [subfolders: subs])

        moved =
          for {from, to} <- moves, l <- lists, l.subfolder_id == from do
            Repo.update_all(where(Wx.List, id: ^l.id), set: [subfolder_id: to])
            l.id
          end

        users = Tree.bump(%{lists: moved, shared_folders: [folder_id], memberships: memberships})
        folder = Repo.get!(SharedFolder, folder_id)
        %Result{value: folder, changes: [folder | Repo.all(where(Wx.List, [l], l.id in ^moved))], users: users}
      else
        :unchanged -> %Result{value: Repo.get!(SharedFolder, folder_id), changes: [], users: []}
        error -> error
      end
    end)
  end

  defp locked_folder(id) do
    with true <- Wx.UUIDv7.valid?(id), [%SharedFolder{deleted_at: nil} = folder] <- Tree.lock_shared_folders([id]) do
      {:ok, folder}
    else
      _ -> {:error, :not_found}
    end
  end

  # Title, icon and colour by the same rules as a folder's own (Wx.SharedFolder.changeset/2).
  defp fields(sub, params) do
    changeset = SharedFolder.changeset(%SharedFolder{title: sub["title"], icon: sub["icon"], color: sub["color"]}, Map.take(params, ["title", "icon", "color"]))

    if changeset.valid? do
      %{title: title, icon: icon, color: color} = Ecto.Changeset.apply_changes(changeset)
      {:ok, Map.merge(sub, %{"title" => title, "icon" => icon, "color" => color})}
    else
      {:error, {:invalid, changeset}}
    end
  end

  defp blank(v) when v in ["", nil], do: nil
  defp blank(v), do: v

  # ── Sharing a private folder ─────────────────────────────────────────────

  @doc """
  Shares a private folder with every folder inside it, and moves in the lists the
  user owns. Lists owned by others stay out, at the top of the user's sidebar;
  their ids come back as `skipped`.

  Alone, it becomes a shared folder of its own and the folders inside it become
  subfolders. With `into` (a shared folder's id) it becomes a subfolder there, in
  `parent_id` if one is given. Subfolders keep the private folders' ids.
  """
  def share_private(%User{} = user, id, params) do
    with {:ok, shared_id} <- Params.id(params, "shared_folder_id"),
         {:ok, membership_id} <- Params.id(params, "membership_id") do
      Result.transact(fn ->
        into = blank(params["into"])
        tree = tree(user, id)
        mine = placed(user, tree)
        lists = Tree.lock_lists(Enum.map(mine, & &1.list_id)) |> Enum.filter(&is_nil(&1.deleted_at))
        locked = PrivateFolder |> where([f], f.id in ^Enum.map(tree, & &1.id)) |> order_by(:id) |> lock("FOR NO KEY UPDATE") |> Repo.all()

        with [private | below] <- if(Enum.any?(locked, & &1.deleted_at), do: [], else: tree),
             {:ok, folder} <- destination(into, shared_id),
             access = Tree.lock_access(lists, folder_ids: List.wrap(into), statuses: ListMembership.statuses()),
             :ok <- if(into, do: Lists.authorize(Permissions.membership_for(access.folder_memberships, user.id), :write_tasks), else: :ok),
             {owned, skipped} = owned(user, mine, lists, access),
             :ok <- room(into, length(owned)),
             {:ok, subs} <- subfolders(folder, private, below, blank(params["parent_id"])) do
          now = DateTime.utc_now()

          {folder, makers} =
            if into do
              Repo.update_all(where(SharedFolder, id: ^into), set: [subfolders: subs])
              {folder, []}
            else
              {:ok, folder} =
                %SharedFolder{id: shared_id, created_by_id: user.id, subfolders: subs}
                |> SharedFolder.changeset(%{"title" => Map.get(params, "title", private.title), "icon" => private.icon, "color" => private.color})
                |> Repo.insert()

              {:ok, makers} = Folders.insert_makers(%FolderMembership{shared_folder_id: folder.id}, user, membership_id, private.sidebar_position)
              {folder, makers}
            end

          owned_ids = Enum.map(owned, & &1.id)
          removed = Enum.filter(access.list_memberships, &(&1.list_id in owned_ids))
          Repo.update_all(where(ListMembership, [m], m.id in ^Enum.map(removed, & &1.id)), set: [deleted_at: now])
          sub_ids = MapSet.new(subs, & &1["id"])
          home = Map.new(mine, &{&1.list_id, &1.private_folder_id})

          Enum.reduce(owned, last_position(folder.id), fn list, previous ->
            position = FractionalIndex.key_between!(previous, nil)
            sub = if MapSet.member?(sub_ids, home[list.id]), do: home[list.id]
            Repo.update_all(where(Wx.List, id: ^list.id), set: [shared_folder_id: folder.id, subfolder_id: sub, position: position])
            position
          end)

          left_out = Enum.filter(mine, &(&1.list_id not in owned_ids))
          Repo.update_all(where(ListMembership, [m], m.id in ^Enum.map(left_out, & &1.id)), set: [private_folder_id: nil])
          gone = Enum.map(tree, & &1.id)
          Repo.update_all(where(PrivateFolder, [f], f.id in ^gone), set: [deleted_at: now, parent_id: nil])

          members = Enum.filter(access.folder_memberships, &(&1.status in ["accepted", "pending"]))

          users =
            Tree.bump(%{
              lists: owned_ids,
              private_folders: gone,
              shared_folders: List.wrap(into),
              memberships: removed ++ left_out ++ members,
              users: [user.id | Enum.map(makers, & &1.user_id)]
            })

          folder = Repo.get!(SharedFolder, folder.id)

          changes =
            [folder | Repo.all(where(PrivateFolder, [f], f.id in ^gone))] ++
              makers ++ Repo.all(where(Wx.List, [l], l.id in ^owned_ids)) ++ Enum.map(removed ++ left_out, &Repo.get!(ListMembership, &1.id))

          %Result{value: %{shared_folder: folder, skipped: Enum.map(skipped, & &1.id)}, changes: changes, users: users}
        else
          [] -> {:error, :not_found}
          error -> error
        end
      end)
    end
  end

  @doc """
  What sharing a private folder would do, for the confirmation: `folders` (the titles
  inside it), `lists` that go along, `skipped` ones that stay (someone else's), and who
  `gains` and `loses` access to any of them.
  """
  def share_change(%User{} = user, id, into \\ nil) do
    into = blank(into)

    case tree(user, id) do
      [] ->
        {:error, :not_found}

      [_ | below] = tree ->
        mine = placed(user, tree)
        ids = Enum.map(mine, & &1.list_id)
        lists = Repo.all(from l in Wx.List, where: l.id in ^ids and is_nil(l.deleted_at))
        members = Repo.all(from m in ListMembership, where: m.list_id in ^ids and m.status == "accepted" and is_nil(m.deleted_at))
        {owned, skipped} = owned(user, mine, lists, %{list_memberships: members})

        if into && not Enum.any?(Wx.Sync.Reads.folder_memberships_for_user(user), &(&1.shared_folder_id == into and &1.status == "accepted")) do
          # Only a folder you're in: otherwise this would list strangers' members.
          {:error, :not_found}
        else
          after_ = if into, do: folder_members(into), else: MapSet.new([user.id])
          before = Map.new(owned, fn l -> {l.id, for(m <- members, m.list_id == l.id, into: MapSet.new(), do: m.user_id)} end)
          union = fn f -> Enum.reduce(owned, MapSet.new(), &MapSet.union(&2, f.(before[&1.id]))) end
          people = fn set -> Repo.all(from u in User, where: u.id in ^MapSet.to_list(set), order_by: u.id) end

          {:ok,
           %{
             folders: Enum.map(below, & &1.title),
             lists: Enum.map(owned, & &1.title),
             skipped: Enum.map(skipped, & &1.title),
             gains: people.(union.(&MapSet.difference(after_, &1))),
             loses: people.(union.(&MapSet.difference(&1, after_)))
           }}
        end
    end
  end

  defp folder_members(id),
    do: Repo.all(from m in FolderMembership, where: m.shared_folder_id == ^id and m.status == "accepted" and is_nil(m.deleted_at), select: m.user_id) |> MapSet.new()

  # The private folder and those inside it, parents first, in sidebar order. [] when it isn't the user's.
  defp tree(user, id) do
    folders = PrivateFolder |> where([f], f.user_id == ^user.id and is_nil(f.deleted_at)) |> Repo.all() |> Enum.sort_by(&{&1.sidebar_position, &1.id})
    walk = fn walk, f, seen -> [f | for(c <- folders, c.parent_id == f.id, c.id not in seen, x <- walk.(walk, c, [c.id | seen]), do: x)] end
    if root = Enum.find(folders, &(&1.id == id)), do: walk.(walk, root, [id]), else: []
  end

  # The user's memberships of the lists in those folders, in sidebar order.
  defp placed(user, tree) do
    ids = Enum.map(tree, & &1.id)

    Repo.all(
      from m in ListMembership,
        where: m.user_id == ^user.id and m.private_folder_id in ^ids and m.status == "accepted" and is_nil(m.deleted_at)
    )
    |> Enum.sort_by(&{&1.sidebar_position, &1.id})
  end

  # The lists in the memberships' order, split into the user's own and other people's.
  defp owned(user, mine, lists, access) do
    by_id = Map.new(lists, &{&1.id, &1})
    owns = for m <- access.list_memberships, m.user_id == user.id, m.role == "owner", m.status == "accepted", into: MapSet.new(), do: m.list_id

    mine
    |> Enum.flat_map(&List.wrap(by_id[&1.list_id]))
    |> Enum.split_with(&(MapSet.member?(owns, &1.id) and not &1.is_inbox and is_nil(&1.shared_folder_id)))
  end

  # The shared folder it goes into, or the new one to be.
  defp destination(nil, id), do: if(Repo.get(SharedFolder, id), do: {:error, :id_taken}, else: {:ok, %SharedFolder{id: id}})
  defp destination(into, _id), do: locked_folder(into)

  defp room(nil, _adding), do: :ok

  defp room(folder_id, adding) do
    there = Repo.aggregate(from(l in Wx.List, where: l.shared_folder_id == ^folder_id and is_nil(l.deleted_at)), :count)
    Wx.Limits.check(:lists_per_folder, there, "This folder is full", adding)
  end

  # The shared folder's subfolders with the private ones added.
  defp subfolders(%SharedFolder{} = folder, private, below, parent_id) do
    as_sub = fn f, parent -> %{"id" => f.id, "title" => f.title, "parent_id" => parent, "icon" => f.icon, "color" => f.color} end

    if folder.title do
      added = [as_sub.(private, parent_id) | Enum.map(below, &as_sub.(&1, &1.parent_id))]

      with :ok <- Wx.Limits.check(:subfolders_per_folder, length(folder.subfolders), "This folder has too many folders", length(added)),
           :ok <- if(is_nil(parent_id) or known(folder.subfolders, parent_id), do: :ok, else: {:error, :not_found}),
           :ok <- if(fits?(folder.subfolders, parent_id, height(added, private.id)), do: :ok, else: too_deep()),
           do: {:ok, folder.subfolders ++ added}
    else
      {:ok, Enum.map(below, &as_sub.(&1, if(&1.parent_id != private.id, do: &1.parent_id)))}
    end
  end

  defp last_position(folder_id),
    do: Repo.one(from l in Wx.List, where: l.shared_folder_id == ^folder_id and is_nil(l.deleted_at), select: max(l.position))
end
