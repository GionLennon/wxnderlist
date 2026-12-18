defmodule Wx.MCP.Folders do
  @moduledoc """
  The MCP tools for folders: private ones (which can nest), shared ones, and the
  folders inside a shared folder (`Wx.SubFolders`), which group its lists for
  everyone in it and grant nothing.
  """

  alias Wx.{PrivateFolder, SubFolders, Web}
  alias Wx.Sync.Reads

  @doc "Every folder of the user's, as the `folders` tool lists them."
  def all(user) do
    private = for f <- Reads.private_folders(user), do: %{id: f.id, title: f.title, shared: false, parent_id: f.parent_id, icon: f.icon, color: f.color}

    shared =
      for f <- shared_folders(user), row <- [%{id: f.id, title: f.title, shared: true, parent_id: nil, icon: f.icon, color: f.color} | Enum.map(f.subfolders, &sub_json(f, &1))], do: row

    Enum.sort_by(private ++ shared, &String.downcase(&1.title || ""))
  end

  defp sub_json(f, s),
    do: %{id: s["id"], title: s["title"], shared: true, parent_id: SubFolders.known(f.subfolders, s["parent_id"]) || f.id, shared_folder_id: f.id, icon: s["icon"], color: s["color"]}

  defp shared_folders(user) do
    ids = for m <- Reads.folder_memberships_for_user(user), m.status == "accepted", do: m.shared_folder_id
    Reads.shared_folders_by_ids(user, ids)
  end

  @doc """
  The folder an id or exact title (case aside) names: `{:private, folder}`,
  `{:shared, folder}`, `{:sub, shared_folder, subfolder_id}`, or nil. An id wins over
  a title, and a private folder over a shared one of the same title.
  """
  def find(ref, user) when is_binary(ref) and ref not in ["", "none"] do
    shared = shared_folders(user)

    all =
      for(f <- Reads.private_folders(user), do: {f.id, f.title, {:private, f}}) ++
        for(f <- shared, do: {f.id, f.title, {:shared, f}}) ++
        for(f <- shared, s <- f.subfolders, do: {s["id"], s["title"], {:sub, f, s["id"]}})

    wanted = String.downcase(String.trim(ref))
    found = Enum.find(all, &(elem(&1, 0) == ref)) || Enum.find(all, &(String.downcase(elem(&1, 1) || "") == wanted))
    found && elem(found, 2)
  end

  def find(_ref, _user), do: nil

  @doc "Whether an `update_folder` call changes who can open lists: sharing a private folder, or putting it in a shared one."
  def changes_access?(args, nil), do: args["shared"] == true or args["parent"] not in [nil, "", "none"]

  def changes_access?(args, user) do
    match?({:private, _}, find(args["folder"], user)) and (args["shared"] == true or match?({kind, _} when kind != :private, place(args["parent"], user)))
  end

  # A shared folder, or a spot in one, as {:into, {folder_id, subfolder_id}}; {:private, folder}; nil.
  defp place(ref, user) do
    case find(ref, user) do
      {:private, f} -> {:private, f}
      {:shared, f} -> {:into, {f.id, nil}}
      {:sub, f, id} -> {:into, {f.id, id}}
      nil -> nil
    end
  end

  def create(%{"title" => title} = args, user) do
    shared = args["shared"] == true
    named = args["parent"] not in [nil, "", "none"]
    id = Web.new_id()

    result =
      case named && place(args["parent"], user) do
        false when shared -> Web.api(user, "POST", "shared_folders", %{"id" => id, "title" => title, "membership_id" => Web.new_id()})
        false -> Web.api(user, "POST", "private_folders", %{"id" => id, "title" => title})
        nil -> missing(args["parent"])
        {:private, _} when shared -> {:error, "A shared folder can't sit inside a private one."}
        {:private, f} -> Web.api(user, "POST", "private_folders", %{"id" => id, "title" => title, "parent_id" => f.id})
        {:into, {folder_id, parent}} -> Web.api(user, "POST", "shared_folders/#{folder_id}/subfolders", %{"id" => id, "title" => title, "parent_id" => parent})
      end

    with {:ok, _} <- result, do: {:ok, %{folder: id}}
  end

  def delete(%{"folder" => ref}, user) do
    case find(ref, user) do
      {:private, f} -> with {:ok, _} <- Web.delete(user, PrivateFolder, "private_folders", f.id), do: {:ok, %{deleted: f.id}}
      {:sub, f, id} -> with {:ok, _} <- Web.api(user, "DELETE", "shared_folders/#{f.id}/subfolders/#{id}", %{}), do: {:ok, %{deleted: id}}
      {:shared, _} -> {:error, "\"#{ref}\" is a shared folder: those aren't deleted here."}
      nil -> missing(ref)
    end
  end

  @doc "Renames, restyles or moves a folder. `look`: the icon and colour to write (\"\" takes one away)."
  def update(%{"folder" => ref} = args, look, user) do
    changes = args |> Map.take(["title"]) |> Map.merge(look)

    case find(ref, user) do
      {:private, f} -> update_private(f, args, changes, user)
      {:sub, f, id} -> update_sub(f, id, args, changes, user)
      {:shared, _} -> {:error, "\"#{ref}\" is a shared folder: its own name and look aren't changed here, only the folders inside it."}
      nil -> missing(ref)
    end
  end

  defp update_private(f, args, changes, user) do
    named = args["parent"] not in [nil, "", "none"]

    case {args["shared"] == true, named && place(args["parent"], user)} do
      {_, nil} -> missing(args["parent"])
      {true, {:private, _}} -> {:error, "A shared folder can't sit inside a private one."}
      {true, false} -> share(f, %{}, changes, user)
      {_, {:into, {folder_id, parent}}} -> share(f, %{"into" => folder_id, "parent_id" => parent}, changes, user)
      {false, {:private, p}} -> write(f, Map.put(changes, "parent_id", p.id), user)
      {false, false} -> write(f, if(Map.has_key?(args, "parent"), do: Map.put(changes, "parent_id", nil), else: changes), user)
    end
  end

  defp write(f, changes, _user) when changes == %{}, do: {:ok, %{updated: f.id}}
  defp write(f, changes, user), do: with({:ok, _} <- Web.update(user, PrivateFolder, "private_folders", f.id, changes), do: {:ok, %{updated: f.id}})

  # The folders inside it go along, and the lists the user owns. A new name or look first, while it's still theirs alone.
  defp share(f, where, changes, user) do
    shared_id = Web.new_id()

    with {:ok, _} <- write(f, changes, user),
         {:ok, change} <- SubFolders.share_change(user, f.id, where["into"]),
         {:ok, _} <- Web.api(user, "POST", "private_folders/#{f.id}/share", Map.merge(%{"shared_folder_id" => shared_id, "membership_id" => Web.new_id()}, where)) do
      {:ok,
       %{
         # Put in a shared folder it keeps its id; on its own it's a new shared folder.
         updated: if(where["into"], do: f.id, else: shared_id),
         folders_along: change.folders,
         lists_along: change.lists,
         lists_left_out: change.skipped,
         gained_access: Enum.map(change.gains, & &1.name),
         lost_access: Enum.map(change.loses, & &1.name)
       }}
    end
  end

  defp update_sub(f, id, args, changes, user) do
    parent =
      case {Map.has_key?(args, "parent"), args["parent"]} do
        {false, _} -> :keep
        {true, none} when none in [nil, "", "none"] -> {:ok, nil}
        {true, ref} -> place(ref, user)
      end

    folder_id = f.id

    case parent do
      :keep -> write_sub(f, id, changes, user)
      {:ok, nil} -> write_sub(f, id, Map.put(changes, "parent_id", nil), user)
      {:into, {^folder_id, to}} -> write_sub(f, id, Map.put(changes, "parent_id", to), user)
      nil -> missing(args["parent"])
      _ -> {:error, "A folder inside a shared folder stays in it: it only moves between that folder's own folders."}
    end
  end

  defp write_sub(_f, id, changes, _user) when changes == %{}, do: {:ok, %{updated: id}}
  defp write_sub(f, id, changes, user), do: with({:ok, _} <- Web.api(user, "PUT", "shared_folders/#{f.id}/subfolders/#{id}", changes), do: {:ok, %{updated: id}})

  defp missing(ref), do: {:error, "No folder matching \"#{ref}\" (see folders)."}

  @doc "Moves a list to a folder by id, or out of the one it's in (\"none\")."
  def move_list(user, list, ref) do
    dest = if ref != "none", do: ref

    case dest && Enum.find(shared_folders(user), &SubFolders.known(&1.subfolders, dest)) do
      %{id: id} when id == list.shared_folder_id -> place_list(user, list, dest)
      %{id: id} -> move(user, list, id, dest)
      nil -> move_list_to(user, list, dest, Enum.any?(Reads.private_folders(user), &(&1.id == dest)))
    end
  end

  defp move_list_to(_user, %{shared_folder_id: shared}, _dest, true) when shared != nil, do: {:error, "Move out of the shared folder first."}

  defp move_list_to(user, %{shared_folder_id: shared} = list, dest, private) when private or (is_nil(dest) and is_nil(shared)) do
    m = Enum.find(Reads.memberships_for_user(user), &(&1.list_id == list.id))

    if m,
      do: Web.update(user, Wx.ListMembership, "list_memberships", m.id, %{"private_folder_id" => dest}),
      else: {:error, "Not a member."}
  end

  # Its own shared folder: right inside it, out of a folder in there.
  defp move_list_to(user, %{shared_folder_id: shared} = list, shared, _private), do: place_list(user, list, nil)
  defp move_list_to(user, list, dest, _private), do: move(user, list, dest, nil)

  defp place_list(_user, %{subfolder_id: sub}, sub), do: {:ok, nil}
  defp place_list(user, list, sub), do: Web.update(user, Wx.List, "lists", list.id, %{"subfolder_id" => sub})

  defp move(user, list, folder_id, sub),
    do: Web.api(user, "POST", "lists/#{list.id}/move", %{"membership_id" => Web.new_id(), "shared_folder_id" => folder_id, "subfolder_id" => sub})
end
