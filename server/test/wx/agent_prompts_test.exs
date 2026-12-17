defmodule Wx.AgentPromptsTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Agents
  alias Wx.Api.Router

  @fixture Path.expand("../../../fixtures/agent_prompts.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "the Claude Code Watching prompt and profile are exactly fixtures/agent_prompts.json's (every app copies this text)" do
    for c <- @fixture["watch"] do
      agent = %Wx.User{id: c["id"], name: c["name"], assistant: c["assistant"]}
      assert Agents.profile_name(agent) == c["profile"], c["name"]
      assert Agents.watch_prompt(agent, c["server"]) == c["watch_prompt"], c["name"]
    end
  end

  test "the prompt signs in on the given server with the person's yes, not a token, then installs the skill and watches as that profile" do
    for c <- @fixture["watch"] do
      prompt = c["watch_prompt"]
      p = c["profile"]
      assert prompt =~ "`wx login -p #{p} --agent #{c["id"]} --server #{c["server"]}`"
      assert prompt =~ "`wx skill install`"
      assert prompt =~ "`wx watch -p #{p} --only assigned,comment,mentioned --assignee me --others --exit-on-event --json`"
      assert prompt =~ "`wx agent queue -p #{p} --json`"
      assert prompt =~ "README"
      # No fixed host: only the server it was given.
      for host <- ["wxnderlist.app", "localhost"], not String.contains?(c["server"], host), do: refute(prompt =~ host)
      refute prompt =~ "--token"
    end
  end

  test "your agents come with the prompt for the server the app named; a bad or missing address falls back to this server's own" do
    ann = user!("ann")
    {:ok, %{agent: agent}} = Agents.create(ann, "Garden", "claude")

    prompt = fn params ->
      {:ok, %{agents: [a]}} = Router.call("GET", "agents", params, ann)
      a.prompts.watch
    end

    assert prompt.(%{"server" => "https://lists.example.org/"}) == Agents.watch_prompt(agent, "https://lists.example.org")
    own = Agents.watch_prompt(agent, WxWeb.Endpoint.url())
    for bad <- [nil, "", "javascript:alert(1)", "lists.example.org", "ftp://x.org"], do: assert(prompt.(%{"server" => bad}) == own)
    assert prompt.(%{}) == own

    # Older apps ask for the prompt with a token: the same prompt, without it.
    {:ok, reply} = Router.call("POST", "agents/#{agent.id}/token", %{"server" => "https://lists.example.org/"}, ann)
    assert Wx.Accounts.user_for_token(reply.token).id == agent.id and reply.profile == "claude-garden"
    assert reply.watch_prompt == Agents.watch_prompt(agent, "https://lists.example.org")
  end

  test "the chat and scheduled-task prompts ask nothing only the person can do: they say to turn the connector on" do
    prompts = Agents.prompts(%Wx.User{name: "Garden", assistant: "claude"})
    assert prompts.chat =~ "work_queue" and prompts.chat =~ "tell me to turn on the Garden connector"
    assert prompts.schedule =~ "needs the Garden connector turned on"
  end

  test "each agent says where it works: its shared folders and lists", _ do
    ann = user!("ann")
    {:ok, agent} = Agents.create_identity(ann, "Helper", nil)
    folder = Wx.UUIDv7.generate()
    {:ok, _} = Wx.Web.api(ann, "POST", "shared_folders", %{"id" => folder, "membership_id" => Wx.UUIDv7.generate(), "title" => "Work"})
    {:ok, _} = Wx.Repo.transaction(fn -> Wx.Folders.add_agent_in_transaction(ann, agent.id, folder) end)
    trip = list!(ann, "Trip")
    {:ok, _} = Wx.Web.api(ann, "POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => trip.id, "agent_id" => agent.id})
    {:ok, %{agents: [a]}} = Router.call("GET", "agents", %{}, ann)
    assert a.works_in == [%{kind: "folder", id: folder, title: "Work"}, %{kind: "list", title: "Trip"}]
    assert a.works_in_hidden == 0
  end
end
