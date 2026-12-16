defmodule Wx.Sync.Tree do
  @moduledoc """
  Locking and revision propagation for the entity tree.

  Every write runs in one transaction and follows the same steps:

  1. Lock rows in the global order: tasks, a to-do's children (notes,
     comments, subtasks, links…), lists, private_folders, shared_folders,
     list_memberships, folder_memberships, users, roots, each level sorted by
     id. Every transaction climbs the same way, so two writes can't deadlock.
  2. Check permissions and the base revision, then write.
  3. `bump/1`: increment `revision` once on every touched row and every
     ancestor up to each affected user's root.

  A list is reached through its list_memberships, or, when it's in a shared
  folder, through the folder and its folder_memberships. `lock_access/2`
  returns whichever applies, as an `Access`.

  Newly inserted rows start at revision 1 and are not bumped. Rows that were
  updated or soft-deleted are passed to `bump/1` so their revision moves.
  """

  import Ecto.Query
  alias Wx.{FolderMembership, ListMembership, Repo, Root, SharedFolder, Task, User}

  defmodule Access do
    @moduledoc "The locked access rows for a set of lists."
    defstruct lists: [], folders: [], list_memberships: [], folder_memberships: []

    @doc "The user's membership granting access to the list (list or folder membership)."
    def member(%__MODULE__{} = access, list_id, user_id) do
      access |> members_of(list_id) |> Enum.find(&(&1.user_id == user_id and is_nil(&1.deleted_at)))
    end

    @doc "Every membership granting access to the list."
    def members_of(%__MODULE__{} = access, list_id) do
      case Enum.find(access.lists, &(&1.id == list_id)) do
        %{shared_folder_id: nil} -> Enum.filter(access.list_memberships, &(&1.list_id == list_id))
        %{shared_folder_id: folder_id} -> Enum.filter(access.folder_memberships, &(&1.shared_folder_id == folder_id))
        nil -> []
      end
    end

    def memberships(%__MODULE__{} = access), do: access.list_memberships ++ access.folder_memberships
    def accepted(%__MODULE__{} = access), do: access |> memberships() |> Enum.filter(&(&1.status == "accepted"))

    @doc "Everyone who sees the list: accepted members and invited (pending) ones."
    def seeing(%__MODULE__{} = access), do: access |> memberships() |> Enum.filter(&(&1.status in ["accepted", "pending"]))
  end

  @doc "Locks a task (live or deleted)."
  def lock_task(id) do
    Task |> where(id: ^id) |> lock("FOR NO KEY UPDATE") |> Repo.one()
  end

  @doc "Locks lists by id, sorted. Returns live and deleted rows."
  def lock_lists(ids), do: lock_ids(Wx.List, ids)

  @doc "Locks shared folders by id, sorted."
  def lock_shared_folders(ids), do: lock_ids(SharedFolder, ids)

  @doc """
  Locks everything that grants access to the given (already locked) lists:
  their shared folders, list memberships and folder memberships, in order.

  Options:
    * `:statuses` - which statuses to include (default: accepted and pending,
      the people who see the list; an invitation downloads it, hidden until accepted)
    * `:folder_ids` - extra shared folders whose memberships to lock
    * `:extra_list_membership_ids`, `:extra_folder_membership_ids` - rows to
      include regardless of status
  """
  def lock_access(lists, opts \\ []) do
    statuses = Keyword.get(opts, :statuses, ["accepted", "pending"])
    direct_ids = for l <- lists, is_nil(l.shared_folder_id), do: l.id

    folder_ids =
      lists
      |> Enum.map(& &1.shared_folder_id)
      |> Enum.concat(Keyword.get(opts, :folder_ids, []))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    folders = lock_shared_folders(folder_ids)
    extra_lm = Keyword.get(opts, :extra_list_membership_ids, [])
    extra_fm = Keyword.get(opts, :extra_folder_membership_ids, [])

    # A list in a shared folder has no list memberships to lock, and one outside has no folder's:
    # nothing to ask for is no query.
    list_memberships =
      if direct_ids == [] and extra_lm == [] do
        []
      else
        ListMembership
        |> where(
          [m],
          (m.list_id in ^direct_ids and m.status in ^statuses and is_nil(m.deleted_at)) or
            m.id in ^extra_lm
        )
        |> order_by(:id)
        |> lock("FOR NO KEY UPDATE")
        |> Repo.all()
      end

    folder_memberships =
      if folder_ids == [] and extra_fm == [] do
        []
      else
        FolderMembership
        |> where(
          [m],
          (m.shared_folder_id in ^folder_ids and m.status in ^statuses and is_nil(m.deleted_at)) or
            m.id in ^extra_fm
        )
        |> order_by(:id)
        |> lock("FOR NO KEY UPDATE")
        |> Repo.all()
      end

    %Access{lists: lists, folders: folders, list_memberships: list_memberships, folder_memberships: folder_memberships}
  end

  @doc """
  Bumps every touched row and its ancestors once.

  `touched` keys (all optional):
    * `:tasks`, `:lists`, `:shared_folders`, `:private_folders` - ids
    * `:memberships` - `%ListMembership{}` / `%FolderMembership{}` rows (already locked)
    * `:users` - extra user ids whose user and root must bump

  Returns the ids of every user whose root was bumped, for broadcasting.
  """
  def bump(touched) do
    memberships = touched |> Map.get(:memberships, []) |> Enum.uniq_by(&{&1.__struct__, &1.id})

    user_ids =
      memberships
      |> Enum.map(& &1.user_id)
      |> Enum.concat(Map.get(touched, :users, []))
      |> Enum.uniq()
      |> Enum.sort()

    users = lock_users_and_roots(user_ids)
    root_ids = users |> Enum.map(& &1.root_id) |> Enum.uniq()
    for u <- users, do: record_root_owner(u.root_id, u.id)

    # Leaf rows of any other type: [{Schema, id}, ...]
    leaves = touched |> Map.get(:rows, []) |> Enum.group_by(fn {schema, _} -> schema end, fn {_, id} -> id end)

    increment_all(
      [
        {Task, Map.get(touched, :tasks, [])},
        {Wx.List, Map.get(touched, :lists, [])},
        {SharedFolder, Map.get(touched, :shared_folders, [])},
        {Wx.PrivateFolder, Map.get(touched, :private_folders, [])},
        {Wx.ListPreference, Map.get(touched, :list_preferences, [])}
      ] ++
        Enum.to_list(leaves) ++
        [
          {ListMembership, for(%ListMembership{id: id} <- memberships, do: id)},
          {FolderMembership, for(%FolderMembership{id: id} <- memberships, do: id)},
          {User, user_ids},
          {Root, root_ids}
        ]
    )

    user_ids
  end

  @doc """
  Bumps the given lists and everything above them: shared folders, every
  membership (accepted or invited), users and roots. `access` must have been locked.
  """
  def bump_lists(list_ids, %Access{} = access, extra \\ %{}) do
    folder_ids =
      for l <- access.lists, l.id in list_ids, not is_nil(l.shared_folder_id), uniq: true, do: l.shared_folder_id

    bump(
      extra
      |> Map.update(:lists, list_ids, &(&1 ++ list_ids))
      |> Map.update(:shared_folders, folder_ids, &(&1 ++ folder_ids))
      |> Map.update(:memberships, Access.seeing(access), &(&1 ++ Access.seeing(access)))
    )
  end

  # Users and their roots in one query, in user order. The global order is users then roots;
  # taking each user's root with it is the same safety: a root has exactly one user (a unique
  # index on users.root_id) and is only locked here, so whoever waits for a root already holds
  # its user, and users are taken in id order.
  defp lock_users_and_roots(user_ids) do
    ids = user_ids |> Enum.reject(&is_nil/1) |> Enum.uniq() |> Enum.sort()

    if ids == [] do
      []
    else
      from(u in User, join: r in Root, on: r.id == u.root_id, where: u.id in ^ids, order_by: u.id, select: u)
      |> lock("FOR NO KEY UPDATE")
      |> Repo.all()
    end
  end

  defp lock_ids(schema, ids) do
    ids = ids |> Enum.reject(&is_nil/1) |> Enum.uniq() |> Enum.sort()
    if ids == [], do: [], else: lock_sorted(schema, ids)
  end

  defp lock_sorted(schema, ids) do
    schema
    |> where([r], r.id in ^ids)
    |> order_by(:id)
    |> lock("FOR NO KEY UPDATE")
    |> Repo.all()
  end

  # Every table's +1 in one statement: an UPDATE per table, each a CTE, their RETURNING together.
  # One round trip instead of one a table (4 to 6 for a to-do in a shared list), so the write
  # holds its connection for less. The same rows and the same +1 as an UPDATE each: they're
  # locked already (the lock steps above, in the global order), so the order the CTEs run in
  # doesn't matter.
  defp increment_all(groups) do
    # One UPDATE a table (a row twice in one statement would move once, by chance): ids merged by table.
    groups =
      groups
      |> Enum.reduce([], fn {schema, ids}, acc ->
        if List.keymember?(acc, schema, 0), do: List.keystore(acc, schema, 0, {schema, elem(List.keyfind(acc, schema, 0), 1) ++ ids}), else: acc ++ [{schema, ids}]
      end)
      |> Enum.map(fn {schema, ids} -> {schema, ids |> Enum.reject(&is_nil/1) |> Enum.uniq()} end)
      |> Enum.reject(fn {_, ids} -> ids == [] end)

    unless groups == [] do
      now = NaiveDateTime.utc_now()
      cols = [:list_id, :user_id, :shared_folder_id]

      ctes =
        groups
        |> Enum.with_index()
        |> Enum.map(fn {{schema, _ids}, i} ->
          fields = schema.__schema__(:fields)
          placing = Enum.map_join(cols, ", ", fn c -> if c in fields, do: ~s("#{c}"), else: "NULL::uuid AS #{c}" end)
          ~s|u#{i} AS (UPDATE "#{schema.__schema__(:source)}" SET revision = revision + 1, updated_at = $1 WHERE id = ANY($#{i + 2}) RETURNING #{i} AS k, id, revision, #{placing})|
        end)

      selects = groups |> Enum.with_index() |> Enum.map_join(" UNION ALL ", fn {_, i} -> "SELECT * FROM u#{i}" end)
      sql = "WITH " <> Enum.join(ctes, ", ") <> " " <> selects
      params = [now | Enum.map(groups, fn {_, ids} -> Enum.map(ids, &Ecto.UUID.dump!/1) end)]
      # Prepared once per shape (which tables), then only executed: planning a CTE each time cost more than it saved.
      name = "wx_bump_" <> (:erlang.md5(sql) |> Base.encode16(case: :lower) |> binary_part(0, 16))
      %{rows: rows} = Repo.query!(sql, params, cache_statement: name)

      schemas = groups |> Enum.with_index() |> Map.new(fn {{schema, _}, i} -> {i, schema} end)

      rows
      |> Enum.group_by(fn [k | _] -> schemas[k] end, fn [_k, id, revision, list_id, user_id, folder_id] ->
        uuid = &(&1 && Ecto.UUID.load!(&1))
        %{id: uuid.(id), revision: revision, list_id: uuid.(list_id), user_id: uuid.(user_id), shared_folder_id: uuid.(folder_id)}
      end)
      |> Enum.each(fn {schema, maps} ->
        keep = [:id, :revision | Enum.filter(cols, &(&1 in schema.__schema__(:fields)))]
        record_bumped(schema, Enum.map(maps, &Map.take(&1, keep)))
      end)
    end

    :ok
  end

  @bumped_key :wx_bumped_revisions

  # What each bumped row's live update needs to place it: whose it is, and where.
  @placing [:list_id, :user_id, :shared_folder_id]


  @doc """
  Every row bumped by the write under way (`Wx.Sync.Result.transact/1` collects
  them): `%{{schema, id} => %{revision: new, list_id: …, user_id: …}}`, from
  the bump's own `UPDATE … RETURNING`. The rows are locked until commit, so
  each revision is exactly the one this write made. Live updates carry them
  so an app can tell a change it can apply on its own (every revision it
  holds is one behind) from one that means it missed something (walk).
  """
  def bumped, do: Process.get(:wx_bumped_revisions, %{})

  @doc false
  def collect_bumped(fun) do
    outer = Process.put(@bumped_key, %{})

    try do
      result = fun.()
      {result, bumped()}
    after
      inner = bumped()
      if outer, do: Process.put(@bumped_key, Map.merge(outer, inner, &merge_bumped/3)), else: Process.delete(@bumped_key)
    end
  end

  defp merge_bumped(_key, a, b), do: Map.merge(a, b, fn
    :owners, x, y -> Enum.uniq(x ++ y)
    _, _, y -> y
  end)

  @doc """
  Records a row the write bumped itself, in the same UPDATE that changed it (its revision one
  more than the locked row's): one query instead of two. It's then left out of `bump/1`'s
  touched rows, so it still moves exactly once.
  """
  def record_written(schema, row) do
    fields = [:id, :revision | Enum.filter(@placing, &(&1 in schema.__schema__(:fields)))]
    record_bumped(schema, [Map.take(row, fields)])
  end

  defp record_bumped(schema, rows) do
    if Process.get(@bumped_key) do
      Process.put(@bumped_key, Enum.reduce(rows, bumped(), fn row, acc ->
        Map.update(acc, {schema, row.id}, row, &Map.merge(&1, row))
      end))
    end

    :ok
  end

  defp record_root_owner(root_id, user_id) do
    # Outside a write that collects (deleting an account), the new revision isn't
    # published, so GET /root must not trust what it knows of this root.
    unless Process.get(@bumped_key), do: Wx.RootRevisions.forget([root_id])

    if Process.get(@bumped_key) do
      Process.put(@bumped_key, Map.update(bumped(), {Root, root_id}, %{id: root_id, owners: [user_id]}, fn r ->
        Map.update(r, :owners, [user_id], &Enum.uniq([user_id | &1]))
      end))
    end
  end
end
