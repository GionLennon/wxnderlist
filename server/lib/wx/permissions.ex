defmodule Wx.Permissions do
  @moduledoc """
  Roles mapped to capabilities. Every write checks here first.

  A user's access to a list comes from exactly one membership: a
  `ListMembership` for a list that isn't in a shared folder, or a
  `FolderMembership` for the shared folder that contains it. Both carry the
  same `role`, `status`, `can_invite` and `deleted_at`, so the same rules apply.

  Roles, most access first (the apps' words in brackets):

    * `owner` (Owner) - everything. The only one who can delete the list or
      folder, move a list that's shared on its own into a shared folder
      (out of one, or between two, takes an editor there), change or remove
      an owner, or make someone an owner. Owners can't leave (deleting your
      account hands ownership on: `Wx.Memberships.heir/2`).
    * `admin` (Can edit and invite) - everything an editor can, plus: invite
      people (as admin or less), make, change and turn off invite links,
      change the role of anyone who isn't an owner (never to owner), remove
      anyone who isn't an owner, delete other people's comments. Can't
      delete the list or folder, touch an owner's membership, or make anyone
      owner. Can leave.
    * `editor` (Can edit) - to-dos, notes, comments, renaming.
    * `commenter` (Can comment) - read and comment.
    * `viewer` (Can view) - read.

  `can_invite` on an editor still lets them invite (as editor or less), as
  before there was an admin role. No app sets it any more; those rows are left
  as they are rather than migrated to admin, so nobody gains the right to
  change or remove members without being given it.

  An agent is a member only where its person is, with no more access than they
  have (`agent_access/2`, `Wx.Agents.may_join/3`).

  Capabilities:

    * `:read` - see the list (or folder) and its to-dos
    * `:comment` - comment on to-dos
    * `:write_tasks` - create, edit, complete, move, delete to-dos
    * `:rename` - rename the list or folder
    * `:invite` - invite people (editors need `can_invite`); `can_grant?/2` says as what
    * `:manage_members` - change roles, remove other members; `can_manage?/2` says whose
    * `:delete` - delete the list or folder
    * `:leave` - remove your own membership

  Only an accepted, live membership grants anything. The same rules are in
  `fixtures/roles.json`, which WxCore's `Roles` passes too.
  """

  @roles ~w(owner admin editor commenter viewer)

  @capabilities %{
    "owner" => [:read, :comment, :write_tasks, :rename, :invite, :manage_members, :delete],
    "admin" => [:read, :comment, :write_tasks, :rename, :invite, :manage_members, :leave],
    "editor" => [:read, :comment, :write_tasks, :rename, :leave],
    "commenter" => [:read, :comment, :leave],
    "viewer" => [:read, :leave]
  }

  @doc "Every role, most access first."
  def roles, do: @roles

  def actions, do: [:read, :comment, :write_tasks, :rename, :invite, :manage_members, :delete, :leave]

  @doc "Whether the membership (list or folder) allows the action."
  def can?(nil, _action), do: false
  def can?(%{status: status}, _action) when status != "accepted", do: false
  def can?(%{deleted_at: deleted_at}, _action) when not is_nil(deleted_at), do: false
  def can?(%{role: "editor", can_invite: true}, :invite), do: true
  def can?(%{role: role}, action), do: action in Map.get(@capabilities, role, [])

  @doc """
  Whether `me` may give someone `role`: inviting them, with an invite link, or
  changing their role. Owner takes an owner; admin takes someone who manages
  members (owner or admin); the rest take the right to invite.
  """
  def can_grant?(me, "owner"), do: can?(me, :delete) and me.role == "owner"
  def can_grant?(me, "admin"), do: can?(me, :manage_members)
  def can_grant?(me, role) when role in ~w(editor commenter viewer), do: can?(me, :invite)
  def can_grant?(_me, _role), do: false

  @doc "Whether `role` gives no more access than `other` (an agent added by someone is never above them)."
  def at_most?(role, other) do
    index = &Enum.find_index(@roles, fn r -> r == &1 end)
    is_integer(index.(role)) and is_integer(index.(other)) and index.(role) >= index.(other)
  end

  @doc """
  `can_invite` on a new membership: only from someone who manages members (owner or
  admin), and never on an agent (whoever adds their own agent would get the right
  through it). Otherwise false, whatever the request says.
  """
  def may_set_can_invite?(me, params) do
    Map.get(params, "can_invite") == true and not Map.has_key?(params, "agent_id") and can?(me, :manage_members)
  end

  @doc "Whether `me` may change or remove `target` (someone else's membership): owners anyone's, admins anyone's but an owner's."
  def can_manage?(me, target), do: can?(me, :manage_members) and (me.role == "owner" or target.role != "owner")

  @doc """
  What an agent may have on a list or folder, given its person's membership there:
  `agent`'s own role and `can_invite`, but no more than the person's.
  """
  def agent_access(agent, person) do
    %{
      role: if(at_most?(agent.role, person.role), do: agent.role, else: person.role),
      can_invite: agent.can_invite and can?(person, :invite)
    }
  end

  @doc "Finds the user's live membership among already-loaded memberships."
  def membership_for(memberships, user_id) do
    Enum.find(memberships, &(&1.user_id == user_id and is_nil(&1.deleted_at)))
  end
end
