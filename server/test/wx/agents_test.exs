defmodule Wx.AgentsTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Agents, Repo}
  alias Wx.Api.Router

  test "an agent joins your list right away, gets assigned, and acts with its own token", _ do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "House")
    share!(ann, list, bob)

    {:ok, %{agent: agent_json, token: token}} = Router.call("POST", "agents", %{"name" => "Helper"}, ann)
    assert agent_json.kind == "agent" and agent_json.owner_id == ann.id
    agent = Wx.Accounts.user_for_token(token)
    assert agent.id == agent_json.id

    {:ok, %{object: m}} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => agent.id, "role" => "editor"}, ann)
    assert m.status == "accepted"

    # Someone else can't invite your agent.
    other = list!(bob, "Bob's")
    assert {:error, 404, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => other.id, "agent_id" => agent.id}, bob)

    # Assign it a to-do; it comments and completes, as itself.
    task = task!(ann, list, "Pick a paint colour")
    {:ok, _} = Router.call("PUT", "tasks/#{task.id}", %{"revision" => reload(task).revision, "assignee_id" => agent.id}, ann)
    assert Wx.Web.tasks(agent, {:smart, "assigned"}) |> Enum.map(& &1.id) == [task.id]
    {:ok, %{object: c}} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => "Sage green."}, agent)
    assert c.author_id == agent.id
    {:ok, _} = Router.call("PUT", "tasks/#{task.id}", %{"revision" => reload(task).revision, "completed" => true}, agent)
    assert Repo.get!(Wx.Task, task.id).completed_by_id == agent.id
  end

  test "only your agents are listed, tokened or deleted; deleting your account deletes them" do
    ann = user!("ann")
    bob = user!("bob")
    {:ok, %{agent: a}} = Agents.create(ann, "Helper")
    assert [%{id: id}] = Agents.list(ann)
    assert id == a.id
    assert Agents.list(bob) == []
    assert {:error, :not_found} = Agents.token(bob, a.id)
    assert {:ok, %{token: _}} = Agents.token(ann, a.id)
    assert {:error, :forbidden} = Agents.create(Repo.get!(Wx.User, a.id), "Agent's agent")

    :ok = Wx.Accounts.delete_account(ann)
    assert Repo.get!(Wx.User, a.id).deleted_at
  end

  test "deleting an agent takes it off every list" do
    ann = user!("ann")
    list = list!(ann, "House")
    {:ok, %{agent: a}} = Agents.create(ann, "Helper")
    {:ok, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => a.id}, ann)
    :ok = Agents.delete(ann, a.id)
    refute Wx.Sync.Reads.readable_list?(Repo.get!(Wx.User, a.id), list.id)
  end
end
