defmodule Wx.BlocksTest do
  @moduledoc "Blocking a person (Wx.Blocks, docs/features.md, Report and block): their invitations never reach you."
  use Wx.DataCase, async: true
  use Oban.Testing, repo: Wx.Repo

  import Wx.SyncHelpers
  alias Wx.{Block, FolderMembership, ListMembership, Repo, UUIDv7}
  alias Wx.Api.Router

  defp block!(user, other) do
    {:ok, %{object: block}} = Router.call("POST", "blocks", %{"id" => UUIDv7.generate(), "blocked_user_id" => other.id}, user)
    block
  end

  defp invite(inviter, list, email), do: Router.call("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => list.id, "email" => email}, inviter)

  defp folder!(user, title) do
    {:ok, %{object: folder}} = Router.call("POST", "shared_folders", %{"id" => UUIDv7.generate(), "title" => title}, user)
    folder
  end

  defp folder_invite(inviter, folder, email),
    do: Router.call("POST", "folder_memberships", %{"id" => UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => email}, inviter)

  defp waiting(user, schema), do: Repo.all(from m in schema, where: m.user_id == ^user.id and m.status == "pending" and is_nil(m.deleted_at))

  test "a blocked person's invitation never arrives, and they can't tell it from an address with no account" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    block!(bob, ann)

    blocked = invite(ann, list, bob.email)
    nobody_at = "nobody-#{UUIDv7.generate()}@example.com"
    nobody = invite(ann, list, nobody_at)
    # The same answer: an invitation emailed (to the address with no account only).
    assert blocked == {:ok, %{emailed: bob.email}}
    assert nobody == {:ok, %{emailed: nobody_at}}
    assert [%{args: %{"kind" => "emailed_invitation", "link_id" => link_id}}] = all_enqueued(worker: Wx.Notify.EmailJob)
    assert Repo.get!(Wx.InviteLink, link_id).email == nobody_at
    assert waiting(bob, ListMembership) == []
    # Nothing of the list reached bob.
    refute Wx.Sync.Reads.readable_list?(bob, list.id)
  end

  test "a blocked person can't add you to a shared folder either" do
    ann = user!("ann")
    bob = user!("bob")
    folder = folder!(ann, "Family")
    block!(bob, ann)

    assert {:ok, %{emailed: _}} = folder_invite(ann, folder, bob.email)
    assert all_enqueued(worker: Wx.Notify.EmailJob) == []
    assert waiting(bob, FolderMembership) == []
  end

  test "blocking declines what they've invited you to that's still waiting; others' invitations stay" do
    ann = user!("ann")
    bob = user!("bob")
    cat = user!("cat")
    {:ok, _} = invite(ann, list!(ann, "Trip"), bob.email)
    {:ok, _} = folder_invite(ann, folder!(ann, "Family"), bob.email)
    {:ok, %{object: from_cat}} = invite(cat, list!(cat, "Books"), bob.email)
    assert length(waiting(bob, ListMembership)) == 2
    assert length(waiting(bob, FolderMembership)) == 1

    Phoenix.PubSub.subscribe(Wx.PubSub, Wx.Api.Broadcast.topic(ann.id))
    block!(bob, ann)

    assert [%{id: id}] = waiting(bob, ListMembership)
    assert id == from_cat.id
    assert waiting(bob, FolderMembership) == []
    # Ann's devices hear of it like any decline.
    assert_receive {:wx_change, %{objects: objects}}
    assert Enum.any?(objects, &(&1.type in ["list_membership", "folder_membership"] and &1.deleted_at != nil))
  end

  test "an invitation to join as owner can be declined (and so blocked away)" do
    ann = user!("ann")
    bob = user!("bob")
    {:ok, %{object: m}} = Router.call("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => list!(ann).id, "email" => bob.email, "role" => "owner"}, ann)
    assert {:ok, _} = Router.call("DELETE", "list_memberships/#{m.id}", %{"revision" => m.revision}, bob)
  end

  test "their agents can't invite you, and can't make a list for you" do
    ann = user!("ann")
    bob = user!("bob")
    {:ok, %{agent: agent}} = Wx.Agents.create(ann, "Claude", "claude")
    shared = list!(ann, "Shared")
    share!(ann, shared, bob)
    {:ok, _} = Router.call("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => shared.id, "agent_id" => agent.id}, ann)

    assert {:ok, _} = Wx.Agents.make_list_for(agent, bob.id, "For Bob")
    block!(bob, ann)
    assert Wx.Blocks.blocks?(bob.id, agent)
    assert {:error, "No one called" <> _} = Wx.Agents.make_list_for(agent, bob.id, "Again")
    # An invitation from the agent gets the same answer as one from ann.
    assert Wx.Blocks.may_invite(agent, bob) == {:error, {:no_account, :blocked}}
    assert Wx.Blocks.may_invite(agent, user!("cat")) == :ok
  end

  test "unblocking lets invitations through again" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    block = block!(bob, ann)
    assert {:ok, %{emailed: _}} = invite(ann, list, bob.email)

    assert {:ok, %{object: gone}} = Router.call("DELETE", "blocks/#{block.id}", %{"revision" => block.revision}, bob)
    assert gone.deleted_at
    assert {:ok, %{object: m}} = invite(ann, list, bob.email)
    assert m.user_id == bob.id and m.status == "pending"
  end

  test "the apps get their block list with their own rows: GET /blocks, in the personal fingerprint, live" do
    ann = user!("Annie")
    bob = user!("bob")
    # Someone Bob shares a list with: the block names them (a stranger's wouldn't).
    share!(ann, list!(ann), bob)
    before = Wx.Sync.Reads.personal(bob)
    root = root!(bob).revision
    Phoenix.PubSub.subscribe(Wx.PubSub, Wx.Api.Broadcast.topic(bob.id))

    block = block!(bob, ann)
    assert %{type: "block", user_id: uid, blocked_user_id: aid, blocked_name: "Annie", blocked_email: email} = block
    assert uid == bob.id and aid == ann.id and email == ann.email
    assert root!(bob).revision == root + 1
    assert_receive {:wx_change, %{objects: [%{type: "block", id: id}]}}
    assert id == block.id

    blocked = Wx.Sync.Reads.personal(bob)
    assert blocked != before
    assert {:ok, %{objects: [%{id: ^id, blocked_name: "Annie"}]}} = Router.call("GET", "blocks", %{}, bob)
    # Nobody else's.
    assert {:ok, %{objects: []}} = Router.call("GET", "blocks", %{}, ann)

    {:ok, _} = Router.call("DELETE", "blocks/#{id}", %{"revision" => block.revision}, bob)
    assert {:ok, %{objects: []}} = Router.call("GET", "blocks", %{}, bob)
    assert Wx.Sync.Reads.personal(bob) == before
  end

  test "blocking twice answers with the one block; yourself, nobody, or someone else's block can't be" do
    ann = user!("ann")
    bob = user!("bob")
    first = block!(bob, ann)
    again = block!(bob, ann)
    assert again.id == first.id
    assert Repo.aggregate(from(b in Block, where: b.user_id == ^bob.id), :count) == 1

    assert {:error, 422, %{message: "You can't block yourself."}} = Router.call("POST", "blocks", %{"id" => UUIDv7.generate(), "blocked_user_id" => bob.id}, bob)
    assert {:error, 404, _} = Router.call("POST", "blocks", %{"id" => UUIDv7.generate(), "blocked_user_id" => UUIDv7.generate()}, bob)
    assert {:error, 404, _} = Router.call("DELETE", "blocks/#{first.id}", %{"revision" => first.revision}, ann)
    assert {:error, 422, %{error: "id_taken"}} = Router.call("POST", "blocks", %{"id" => first.id, "blocked_user_id" => bob.id}, ann)
  end
end

defmodule Wx.BlocksLifecycleTest do
  @moduledoc "Blocks' limit, account deletion and deleted_at sweeping (not async: they change app config)."
  use Wx.DataCase, async: false

  import Wx.SyncHelpers
  alias Wx.{Block, Repo, UUIDv7}
  alias Wx.Api.Router

  defp block(user, other), do: Router.call("POST", "blocks", %{"id" => UUIDv7.generate(), "blocked_user_id" => other.id}, user)

  test "there's a most a person can block (blocks_per_person)" do
    Application.put_env(:wxnderlist, :limits, %{blocks_per_person: 1})
    on_exit(fn -> Application.delete_env(:wxnderlist, :limits) end)
    ann = user!("ann")
    {:ok, _} = block(ann, user!("bob"))
    assert {:error, 422, %{message: "You've blocked too many people (at most 1)."}} = block(ann, user!("cat"))
  end

  test "deleting an account deletes its blocks, and others' blocks of it (their devices hear)" do
    ann = user!("ann")
    bob = user!("bob")
    cat = user!("cat")
    {:ok, _} = block(ann, bob)
    {:ok, %{object: cats}} = block(cat, ann)
    Phoenix.PubSub.subscribe(Wx.PubSub, Wx.Api.Broadcast.topic(cat.id))

    :ok = Wx.Accounts.delete_account(ann)

    refute Repo.exists?(from b in Block, where: b.user_id == ^ann.id)
    assert Repo.get(Block, cats.id).deleted_at
    assert {:ok, %{objects: []}} = Router.call("GET", "blocks", %{}, cat)
    assert_receive {:wx_change, %{objects: [%{type: "block", id: id, deleted_at: deleted}]}}
    assert id == cats.id and deleted
  end

  test "an unblocked block is swept 30 days later; sweeping an account takes any left" do
    Application.put_env(:wxnderlist, :sweep_deleted_at, true)
    on_exit(fn -> Application.delete_env(:wxnderlist, :sweep_deleted_at) end)
    ann = user!("ann")
    {:ok, %{object: old}} = block(ann, user!("bob"))
    {:ok, %{object: recent}} = block(ann, user!("cat"))
    {:ok, %{object: live}} = block(ann, user!("dan"))
    ago = fn days -> DateTime.add(DateTime.utc_now(), -days * 86_400) end
    Repo.update_all(where(Block, id: ^old.id), set: [deleted_at: ago.(31)])
    Repo.update_all(where(Block, id: ^recent.id), set: [deleted_at: ago.(29)])

    assert %{blocks: 1} = Wx.DeletedAtSweeper.counts()
    assert %{blocks: 1} = Wx.DeletedAtSweeper.run()
    refute Repo.get(Block, old.id)
    assert Repo.get(Block, recent.id)
    assert Repo.get(Block, live.id)
    assert Wx.DeletedAtSweeper.swept?(old.id)
  end
end
