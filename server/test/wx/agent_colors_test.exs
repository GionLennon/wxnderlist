defmodule Wx.AgentColorsTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{AgentColors, Agents, Repo}
  alias Wx.Api.Router

  @fixture Path.expand("../../../fixtures/agent-avatar.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "the hexagon and colours are fixtures/agent-avatar.json's (WxCore and the web's JS pass it too)" do
    assert AgentColors.hexagon() == @fixture["hexagon"]
    assert AgentColors.order() == @fixture["order"]
    assert AgentColors.light() == @fixture["light"]
    assert AgentColors.dark() == @fixture["dark"]
  end

  test "an agent with no colour gets one from its id, as every client does" do
    for %{"id" => id, "color" => color} <- @fixture["fallback"] do
      assert AgentColors.of(%{id: id, agent_color: nil}) == color
      assert AgentColors.of(%{id: id, agent_color: "nonsense"}) == color
      assert AgentColors.of(%{id: id, agent_color: "teal"}) == "teal"
    end
  end

  test "the next colour is the least used, the first on a tie" do
    for %{"used" => used, "color" => color} <- @fixture["next"], do: assert(AgentColors.next(used) == color, inspect(used))
  end

  test "labels say whose agent it is and what it's doing" do
    for %{"agent" => a, "owner" => o, "status" => s, "label" => l} <- @fixture["labels"], do: assert(AgentColors.label(a, o, s) == l)
  end

  test "a new agent gets the next colour nobody on its owner's lists uses" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "House")
    share!(ann, list, bob)

    {:ok, %{agent: first}} = Agents.create(ann, "Claude", "claude")
    assert first.agent_color == "violet"
    # Ann's agent isn't on a list Bob shares yet: Bob's first agent is violet too.
    {:ok, %{agent: bobs}} = Agents.create(bob, "Helper", nil)
    assert bobs.agent_color == "violet"

    # Bob's agent joins their list: Ann's next agent takes neither violet, nor the colour after.
    add_agent!(bob, list, bobs)
    {:ok, %{agent: second}} = Agents.create(ann, "ChatGPT", "chatgpt")
    assert second.agent_color == "amber"
    add_agent!(ann, list, second)
    {:ok, %{agent: bobs2}} = Agents.create(bob, "Helper 2", nil)
    assert bobs2.agent_color == "teal"
  end

  test "the owner picks a colour; it syncs as the agent's user row, bumping its lists" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "House")
    share!(ann, list, bob)
    {:ok, %{agent: agent}} = Agents.create(ann, "Claude", "claude")
    add_agent!(ann, list, agent)
    before = Repo.get!(Wx.List, list.id).revision

    assert {:ok, %{agent: json}} = Router.call("PUT", "agents/#{agent.id}", %{"agent_color" => "coral"}, ann)
    assert json.agent_color == "coral"
    updated = Repo.get!(Wx.User, agent.id)
    assert updated.agent_color == "coral" and updated.revision > agent.revision
    assert Repo.get!(Wx.List, list.id).revision > before

    # Bob sees it on the synced user.
    assert [%{agent_color: "coral"}] = Wx.Sync.Reads.users_by_ids(bob, [agent.id])

    assert {:error, _} = Agents.update(ann, agent.id, %{"agent_color" => "mauve"})
    assert {:error, :not_found} = Agents.update(bob, agent.id, %{"agent_color" => "teal"})
    assert {:error, _} = Wx.Accounts.update_profile(ann, ann.id, %{"agent_color" => "teal", "revision" => ann.revision})
    assert Repo.get!(Wx.User, agent.id).agent_color == "coral"
  end

  defp add_agent!(owner, list, agent) do
    {:ok, %{object: %{status: "accepted"}}} =
      Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => agent.id, "role" => "editor"}, owner)
  end
end
