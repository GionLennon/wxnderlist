defmodule Wx.Block do
  @moduledoc """
  Someone a person has blocked (`Wx.Blocks`). Belongs to the blocker alone and
  syncs under their root, like a setting. `blocked_name` and `blocked_email` are
  filled in for the wire (the blocked person may share nothing with the blocker
  any more, so their user row may not be on the blocker's devices).
  """
  use Wx.Schema
  import Wx.Schema, only: [synced_fields: 0]

  schema "blocks" do
    field :user_id, :binary_id
    field :blocked_user_id, :binary_id
    field :blocked_name, :string, virtual: true
    field :blocked_email, :string, virtual: true
    synced_fields()
  end
end

defmodule Wx.Blocks do
  @moduledoc """
  Blocking a person (docs/features.md, Report and block). While you block someone:

    * their invitations to lists and shared folders never reach you. Inviting
      you answers exactly as for an address with no account (404 `not_found`),
      so they can't tell a block from a typo. Their agents can't invite you either.
    * invitations from them already waiting for you are declined when you block
      (each a decline of your own, as if you'd clicked Decline).
    * their agent can't make a list for you (`Wx.Agents.make_list_for/3`).

  Invite links aren't stopped: joining by one is your own choice.

  A block is a user-level row (`blocks`): creating or removing one bumps only
  the blocker's user and root, and the apps get the list with the rest of their
  own rows (GET /blocks, in GET /root's `personal` fingerprint). Unblocking
  soft-deletes the row (swept 30 days later, `Wx.DeletedAtSweeper`); declined
  invitations don't come back.
  """

  import Ecto.Query
  alias Wx.{Block, FolderMembership, ListMembership, Repo, User}
  alias Wx.Sync.{Params, Result, Tree}

  @doc "The user's live blocks, oldest first, with the blocked person's name and email."
  def list(%User{id: id}) do
    Block |> where([b], b.user_id == ^id and is_nil(b.deleted_at)) |> order_by(:id) |> Repo.all() |> with_names()
  end

  @doc """
  Whether `blocker_id` blocks `someone` (a user, or their id): the person themself,
  or, for an agent, the person who owns it.
  """
  def blocks?(blocker_id, %User{id: id, owner_id: owner}), do: blocks_any?(blocker_id, Enum.reject([id, owner], &is_nil/1))
  def blocks?(blocker_id, id) when is_binary(id), do: blocks_any?(blocker_id, [id])

  defp blocks_any?(nil, _ids), do: false

  defp blocks_any?(blocker_id, ids) do
    Repo.exists?(from b in Block, where: b.user_id == ^blocker_id and b.blocked_user_id in ^ids and is_nil(b.deleted_at))
  end

  @doc """
  An invitation check: `:ok`, or the very answer an address with no account gets
  (`{:error, :not_found}`), so a blocked inviter learns nothing.
  """
  def may_invite(%User{} = inviter, %User{} = invitee) do
    if blocks?(invitee.id, inviter), do: Wx.SelfHosted.nobody(inviter, :blocked), else: :ok
  end

  @doc """
  Blocks `params["blocked_user_id"]`. The id is the client's (UUIDv7); the same
  create again answers with the row. Then declines what they've invited you to
  that's still waiting, each its own write (`Wx.Memberships.delete/3`,
  `Wx.Folders.delete_membership/3`), broadcast like any decline.
  """
  def create(%User{} = user, params) do
    blocked_id = params["blocked_user_id"]

    with {:ok, id} <- Params.id(params),
         true <- (is_binary(blocked_id) and Wx.UUIDv7.valid?(blocked_id)) || {:error, {:invalid, "blocked_user_id is required"}},
         true <- blocked_id != user.id || {:error, {:invalid, "You can't block yourself."}},
         %User{} <- Repo.one(from u in User, where: u.id == ^blocked_id and is_nil(u.deleted_at)) || {:error, :not_found},
         {:ok, %Result{} = result} <- insert(user, id, blocked_id) do
      decline_waiting(user, blocked_id)
      {:ok, %{result | value: with_name(result.value), changes: with_names(result.changes)}}
    end
  end

  defp insert(user, id, blocked_id) do
    Result.transact(fn ->
      case Repo.get(Block, id) do
        %Block{user_id: owner} = row when owner == user.id ->
          %Result{value: row, changes: [row]}

        %Block{} ->
          {:error, :id_taken}

        nil ->
          live = Repo.one(from b in Block, where: b.user_id == ^user.id and b.blocked_user_id == ^blocked_id and is_nil(b.deleted_at))

          cond do
            # Blocked already (from another device): that block answers.
            live ->
              %Result{value: live, changes: [live]}

            true ->
              with :ok <- Wx.Limits.block(user) do
                row = Repo.insert!(%Block{id: id, user_id: user.id, blocked_user_id: blocked_id})
                %Result{value: row, changes: [row], users: Tree.bump(%{users: [user.id]})}
              end
          end
      end
    end)
  end

  @doc "Unblocks: the block's row is deleted (soft, like any user-level row)."
  def delete(%User{} = user, id, params) do
    with {:ok, base} <- Params.revision(params) do
      Result.transact(fn ->
        case Wx.UUIDv7.valid?(id) && Block |> where(id: ^id) |> lock("FOR NO KEY UPDATE") |> Repo.one() do
          %Block{user_id: owner, deleted_at: nil} = row when owner == user.id ->
            with :ok <- Params.check_revision(row, base) do
              Repo.update_all(where(Block, id: ^id), set: [deleted_at: DateTime.utc_now()])
              users = Tree.bump(%{rows: [{Block, id}], users: [user.id]})
              row = Block |> Repo.get!(id) |> with_name()
              %Result{value: row, changes: [row], users: users}
            end

          _ ->
            {:error, :not_found}
        end
      end)
    end
  end

  # Invitations from them (or their agents) still waiting for me: declined, one write each.
  defp decline_waiting(user, blocked_id) do
    inviters = [blocked_id | Repo.all(from u in User, where: u.owner_id == ^blocked_id, select: u.id)]
    waiting = fn schema -> Repo.all(from m in schema, where: m.user_id == ^user.id and m.status == "pending" and is_nil(m.deleted_at) and m.invited_by_id in ^inviters) end

    results =
      Enum.map(waiting.(ListMembership), &Wx.Memberships.delete(user, &1.id, %{"revision" => &1.revision})) ++
        Enum.map(waiting.(FolderMembership), &Wx.Folders.delete_membership(user, &1.id, %{"revision" => &1.revision}))

    for {:ok, %Result{} = result} <- results, do: Wx.Api.Broadcast.changes(result)
    :ok
  end

  @doc """
  Account deletion: the account's own blocks go at once (nobody else sees them).
  Blocks of the account by other people are deleted like an unblock (soft, swept
  later), so each blocker's devices hear of it and walk. Returns the write, for broadcasting.
  """
  def forget_account(user_id) do
    Result.transact(fn ->
      Repo.delete_all(from b in Block, where: b.user_id == ^user_id)
      rows = Block |> where([b], b.blocked_user_id == ^user_id and is_nil(b.deleted_at)) |> order_by(:id) |> lock("FOR NO KEY UPDATE") |> Repo.all()
      ids = Enum.map(rows, & &1.id)
      Repo.update_all(where(Block, [b], b.id in ^ids), set: [deleted_at: DateTime.utc_now()])
      users = Tree.bump(%{rows: Enum.map(ids, &{Block, &1}), users: Enum.map(rows, & &1.user_id)})
      changes = if ids == [], do: [], else: Block |> where([b], b.id in ^ids) |> order_by(:id) |> Repo.all()
      %Result{value: nil, changes: changes, users: users}
    end)
  end

  def with_name(%Block{} = block), do: hd(with_names([block]))

  @doc """
  Whether `user` knows `other_id`: they share, or once shared, a list or shared folder
  (an invitation counts, waiting, declined or left), or `other_id`'s agent did. Only then
  does blocking or reporting them show their name and email: any user id would otherwise
  answer with who it is.
  """
  def known?(%User{id: id}, id), do: true
  def known?(%User{} = user, other_id) when is_binary(other_id), do: other_id in known_ids(user, [other_id])
  def known?(_user, _other_id), do: false

  defp known_ids(_user, []), do: []

  defp known_ids(%User{id: me}, ids) do
    # Their agents count as them (an agent's invitation is its person's).
    agents = Repo.all(from u in User, where: u.owner_id in ^ids, select: {u.id, u.owner_id})
    who = Map.new(agents) |> Map.merge(Map.new(ids, &{&1, &1}))
    candidates = Map.keys(who)

    lists =
      Repo.all(
        from mine in ListMembership,
          join: theirs in ListMembership,
          on: theirs.list_id == mine.list_id,
          where: mine.user_id == ^me and theirs.user_id in ^candidates,
          distinct: true,
          select: theirs.user_id
      )

    folders =
      Repo.all(
        from mine in FolderMembership,
          join: theirs in FolderMembership,
          on: theirs.shared_folder_id == mine.shared_folder_id,
          where: mine.user_id == ^me and theirs.user_id in ^candidates,
          distinct: true,
          select: theirs.user_id
      )

    invited =
      Repo.all(from(m in ListMembership, where: m.user_id == ^me and m.invited_by_id in ^candidates, select: m.invited_by_id)) ++
        Repo.all(from(m in FolderMembership, where: m.user_id == ^me and m.invited_by_id in ^candidates, select: m.invited_by_id))

    (lists ++ folders ++ invited) |> Enum.map(&who[&1]) |> Enum.uniq()
  end

  def with_names(rows) do
    ids = for %Block{blocked_user_id: id} <- rows, do: id
    owner = Enum.find_value(rows, fn %Block{user_id: u} -> u; _ -> nil end)
    known = if ids == [] or is_nil(owner), do: [], else: known_ids(%User{id: owner}, Enum.uniq(ids))
    people = if known == [], do: [], else: Repo.all(from u in User, where: u.id in ^known)
    users = people |> Wx.UserEmails.as_seen_by(owner) |> Map.new(&{&1.id, {&1.name, &1.email}})

    Enum.map(rows, fn
      %Block{blocked_user_id: id} = b ->
        {name, email} = Map.get(users, id, {nil, nil})
        %{b | blocked_name: name, blocked_email: email}

      other ->
        other
    end)
  end
end
