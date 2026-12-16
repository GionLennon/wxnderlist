defmodule Wx.AgentWorkTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{AgentWork, Agents, MCP}
  alias Wx.Api.Router

  defp agent!(owner, name \\ "Claude") do
    {:ok, %{agent: a}} = Agents.create(owner, name)
    a
  end

  defp add!(owner, list, agent, role \\ "editor") do
    {:ok, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => agent.id, "role" => role}, owner)
  end

  defp assign!(by, task, to), do: {:ok, _} = Router.call("PUT", "tasks/#{task.id}", %{"revision" => reload(task).revision, "assignee_id" => to.id}, by)

  defp comment!(by, task, text) do
    {:ok, %{object: c}} = Router.call("POST", "comments", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "text" => text}, by)
    c
  end

  defp triggers(agent), do: agent |> AgentWork.waiting() |> Enum.map(&{&1.task.id, String.split(&1.trigger, ":") |> hd()})

  test "assigned work waits until the agent answers; only an @mention makes it wait again" do
    ann = user!("ann")
    list = list!(ann, "House")
    claude = agent!(ann)
    add!(ann, list, claude)
    task = task!(ann, list, "Plan the garden")

    assert AgentWork.waiting(claude) == []
    assign!(ann, task, claude)
    assert triggers(claude) == [{task.id, "assigned"}]

    comment!(claude, task, "On it.")
    assert triggers(claude) == []

    # A comment without @claude doesn't wake it, even on its own to-do.
    comment!(ann, task, "Looks good so far")
    assert AgentWork.waiting(claude) == []

    comment!(ann, task, "@Claude add tomatoes too")
    assert [%{trigger: "comment:" <> _, comment: %{text: "@Claude add tomatoes too"}}] = AgentWork.waiting(claude)

    comment!(claude, task, "Added.")
    assert AgentWork.waiting(claude) == []

    # Completed work isn't waiting.
    comment!(ann, task, "thanks")
    {:ok, _} = Router.call("PUT", "tasks/#{task.id}", %{"revision" => reload(task).revision, "completed" => true}, ann)
    assert AgentWork.waiting(claude) == []
  end

  @work_fixture Path.expand("../../../fixtures/agent-work.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "fixtures/agent-work.json: waiting or working, and live until (WxCore passes the same cases)" do
    assert AgentWork.window_seconds() == @work_fixture["window_seconds"]
    time = fn s -> {:ok, t, 0} = DateTime.from_iso8601(s); t end

    for c <- @work_fixture["cases"] do
      state = AgentWork.state(c["assignee"], c["assigned_at"] && time.(c["assigned_at"]), c["claimed"], Enum.map(c["acts"], &{&1["by"], &1["id"]}), c["due_date"] && Date.from_iso8601!(c["due_date"]),
          Date.from_iso8601!(c["today"] || "2026-12-13"), time.(c["now"] || "2026-12-13T10:00:00.000Z"))

      assert state.status == c["status"], c["name"]
      assert (state.live_until && DateTime.to_unix(state.live_until, :millisecond)) == (c["live_until"] && DateTime.to_unix(time.(c["live_until"]), :millisecond)), c["name"]
      for l <- c["live_at"], do: assert(AgentWork.live?(state.live_until, time.(l["now"])) == l["live"], "#{c["name"]} at #{l["now"]}")
    end
  end

  test "a row shows queued until the agent acts on it, then working; handing back ends it" do
    ann = user!("ann")
    list = list!(ann, "House")
    claude = agent!(ann)
    add!(ann, list, claude)
    task = task!(ann, list, "Plan the garden")
    agent_of = fn -> Wx.Web.row_meta([reload(task)], nil, Date.utc_today())[task.id].agent end

    assert agent_of.() == nil
    assign!(ann, task, claude)
    assert agent_of.() == "queued"
    comment!(ann, task, "thanks!")
    assert agent_of.() == "queued"
    {:ok, _} = AgentWork.add_session_link(claude, task.id, "https://claude.ai/code/s1")
    assert agent_of.() == "working"
    assign!(claude, task, ann)
    assert agent_of.() == nil
  end

  test "a mention anywhere it can read waits; its first name is enough" do
    ann = user!("ann")
    list = list!(ann, "House")
    claude = agent!(ann, "Claude (Ann)")
    add!(ann, list, claude)
    task = task!(ann, list, "Paint the fence")

    comment!(ann, task, "what colour, @claude?")
    assert triggers(claude) == [{task.id, "comment"}]
    comment!(claude, task, "Sage.")
    assert triggers(claude) == []
  end

  test "a claim is taken once; claimed work leaves the work queue; only the agent or its owner claims" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "House")
    share!(ann, list, bob)
    claude = agent!(ann)
    add!(ann, list, claude)
    task = task!(ann, list, "Plan")
    assign!(ann, task, claude)
    [%{trigger: trigger}] = AgentWork.waiting(claude)

    assert {:error, :forbidden} = AgentWork.claim(bob, claude, task.id, trigger, "api")
    assert {:error, :not_waiting} = AgentWork.claim(ann, claude, task.id, "assigned:nope", "api")
    assert {:ok, _claim} = AgentWork.claim(ann, claude, task.id, trigger, "api", "https://claude.ai/code/s1")
    assert {:error, :claimed} = AgentWork.claim(claude, claude, task.id, trigger, "mcp")
    assert AgentWork.waiting(claude) == []
    assert [_] = AgentWork.waiting(claude, include_claimed: true)

    # Through the API: the work queue (and its old name), a second claim is a 409; the claim's session is recorded.
    assert {:ok, %{waiting: []}} = Router.call("GET", "agents/#{claude.id}/work_queue", %{}, ann)
    assert {:ok, %{waiting: []}} = Router.call("GET", "agents/#{claude.id}/inbox", %{}, ann)
    assert {:error, 404, _} = Router.call("GET", "agents/#{claude.id}/work_queue", %{}, bob)
    assert {:error, 409, _} = Router.call("POST", "agents/me/claims", %{"task_id" => task.id, "trigger" => trigger}, claude)
    assert Wx.Repo.one(from c in Wx.AgentWork.Claim, where: c.task_id == ^task.id, select: c.session_url) == "https://claude.ai/code/s1"
  end

  test "anyone who can edit a shared list can add their own agent, but not as owner" do
    ann = user!("ann")
    bob = user!("bob")
    cat = user!("cat")
    list = list!(ann, "House")
    share!(ann, list, bob, "editor")
    share!(ann, list, cat, "commenter")
    bobs = agent!(bob, "Claude")

    assert {:error, 403, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => bobs.id, "role" => "owner"}, bob)
    assert {:ok, %{object: %{status: "accepted", role: "editor"}}} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => bobs.id}, bob)

    # A commenter can't add theirs; nor can anyone add someone else's agent.
    cats = agent!(cat)
    assert {:error, 403, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => cats.id}, cat)
    assert {:error, 404, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => cats.id}, bob)

    # Bob still can't invite people.
    assert {:error, 403, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "email" => cat.email}, bob)
  end

  test "Add an Agent: named for its assistant unless named, renamed like anyone (only by its owner), settings only its owner sees" do
    ann = user!("ann")
    bob = user!("bob")
    assert {:ok, %{agent: claude, mcp_url: "http" <> _, token: _}} = Router.call("POST", "agents", %{"assistant" => "claude"}, ann)
    assert claude.name == "Claude" and claude.assistant == "claude" and claude.pickup_from == "owner"
    assert claude.prompts.watch =~ "You are Claude" and hd(claude.walkthrough) =~ "claude.ai/plugins"
    assert {:ok, %{agent: %{name: "ChatGPT", walkthrough: [first | _]}}} = Router.call("POST", "agents", %{"assistant" => "chatgpt"}, ann)
    assert first =~ "chatgpt.com/plugins"
    assert {:ok, %{agent: %{name: "Helper", assistant: nil}}} = Router.call("POST", "agents", %{"name" => "Helper"}, ann)
    assert {:error, 422, _} = Router.call("POST", "agents", %{"assistant" => "gemini"}, ann)

    agent = Wx.Repo.get!(Wx.User, claude.id)
    assert {:error, 404, _} = Router.call("PUT", "users/#{agent.id}", %{"name" => "Robo", "revision" => agent.revision}, bob)
    assert {:ok, %{object: %{name: "Robo"}}} = Router.call("PUT", "users/#{agent.id}", %{"name" => "Robo", "revision" => agent.revision}, ann)

    assert {:ok, %{agent: %{pickup_from: "anyone"}}} = Router.call("PUT", "agents/#{agent.id}", %{"pickup_from" => "anyone"}, ann)
    assert {:error, 422, _} = Router.call("PUT", "agents/#{agent.id}", %{"pickup_from" => "everyone"}, ann)
    assert {:error, 404, _} = Router.call("PUT", "agents/#{agent.id}", %{"pickup_from" => "owner"}, bob)
    # The synced user row doesn't carry the owner-only settings.
    refute Map.has_key?(Wx.Api.Json.encode(Wx.Repo.get!(Wx.User, agent.id)), :pickup_from)
  end

  test "picking up work: only its owner's by default, anyone's in its lists when set" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "House")
    share!(ann, list, bob, "editor")
    agent = agent!(ann, "Claude")
    {:ok, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => agent.id}, ann)
    mine = task!(ann, list, "From Ann")
    {:ok, _} = Router.call("PUT", "tasks/#{mine.id}", %{"revision" => reload(mine).revision, "assignee_id" => agent.id}, ann)
    bobs = task!(bob, list, "From Bob")
    {:ok, _} = Router.call("PUT", "tasks/#{bobs.id}", %{"revision" => reload(bobs).revision, "assignee_id" => agent.id}, bob)
    other = task!(ann, list, "Mentioned by Bob")
    comment!(bob, other, "@claude can you look?")

    titles = fn -> agent.id |> then(&Wx.Repo.get!(Wx.User, &1)) |> AgentWork.waiting() |> Enum.map(& &1.task.title) |> Enum.sort() end
    assert titles.() == ["From Ann"]
    {:ok, _} = Wx.Agents.update(ann, agent.id, %{"pickup_from" => "anyone"})
    assert titles.() == ["From Ann", "From Bob", "Mentioned by Bob"]
  end

  test "your own agent joins a shared folder straight away (as editor or less), and only yours" do
    ann = user!("ann")
    bob = user!("bob")
    folder_id = Wx.UUIDv7.generate()
    {:ok, _} = Router.call("POST", "shared_folders", %{"id" => folder_id, "title" => "Wx", "membership_id" => Wx.UUIDv7.generate()}, ann)
    agent = agent!(ann, "Claude")
    bobs = agent!(bob, "Claude")
    invite = fn by, agent_id, extra -> Router.call("POST", "folder_memberships", Map.merge(%{"id" => Wx.UUIDv7.generate(), "shared_folder_id" => folder_id, "agent_id" => agent_id}, extra), by) end
    assert {:error, 403, _} = invite.(ann, agent.id, %{"role" => "owner"})
    assert {:ok, %{object: %{status: "accepted", role: "editor"}}} = invite.(ann, agent.id, %{})
    assert {:error, _, _} = invite.(ann, bobs.id, %{})
  end

  test "MCP adds where the apps do: at the top, after the starred ones; a batch in its order; the bottom when that's the setting" do
    ann = user!("ann")
    trip = list!(ann, "Trip")
    order = fn -> Wx.Web.tasks_in_list(ann, trip.id) |> Enum.map(& &1.title) end

    {:ok, _} = MCP.call("add_task", %{"list" => trip.id, "title" => "Older"}, ann)
    {:ok, _} = MCP.call("add_task", %{"list" => trip.id, "title" => "Star *"}, ann)
    {:ok, _} = MCP.call("add_task", %{"list" => trip.id, "title" => "Plain"}, ann)
    assert order.() == ["Star", "Plain", "Older"]

    {:ok, %{added: added}} = MCP.call("add_task", %{"list" => trip.id, "titles" => ["One", "Two", "Three"]}, ann)
    assert Enum.map(added, & &1.title) == ["One", "Two", "Three"]
    assert order.() == ["Star", "One", "Two", "Three", "Plain", "Older"]

    {:ok, _} = Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => "new_todo_position", "value" => "bottom"}, ann)
    {:ok, _} = MCP.call("add_task", %{"list" => trip.id, "titles" => ["Last", "Laster"]}, ann)
    assert order.() == ["Star", "One", "Two", "Three", "Plain", "Older", "Last", "Laster"]
  end

  test "an agent makes a list for whoever asked: it's theirs (someone else accepts it first), and the agent fills it in order" do
    ann = user!("ann")
    bob = user!("bob")
    stranger = user!("cat")
    house = list!(ann, "House")
    share!(ann, house, bob)
    claude = agent!(ann)
    add!(ann, house, claude)

    assert {:ok, %{created: %{id: id, for: for, invited: true}}} = MCP.call("create_list", %{"title" => "Camping packing list", "for" => "bob"}, claude)
    assert for == bob.name
    assert {:ok, %{added: added}} = MCP.call("add_task", %{"list" => id, "titles" => ["Tent", "Sleeping bag", "Headlamp"]}, claude)
    assert length(added) == 3

    # Bob isn't the agent's person: it's an invitation, his to accept.
    mine = Wx.Repo.get_by!(Wx.ListMembership, list_id: id, user_id: bob.id)
    assert mine.role == "owner" and mine.status == "pending"
    {:ok, _} = Router.call("PUT", "list_memberships/#{mine.id}", %{"revision" => mine.revision, "status" => "accepted"}, bob)
    assert Wx.Repo.get_by!(Wx.ListMembership, list_id: id, user_id: claude.id).role == "editor"
    assert Wx.Web.tasks_in_list(bob, id) |> Enum.map(& &1.title) == ["Tent", "Sleeping bag", "Headlamp"]
    assert Enum.any?(Wx.Web.readable_lists(bob), &(&1.id == id))

    # Only someone it already shares a list with.
    assert {:error, "No one called" <> _} = MCP.call("create_list", %{"title" => "Spam", "for" => stranger.name}, claude)
    # Without for, the list is for the agent's own person, who needn't share anything with it yet.
    lone = agent!(stranger)
    assert {:ok, %{created: %{id: theirs, for: for}}} = MCP.call("create_list", %{"title" => "Groceries"}, lone)
    assert for == stranger.name
    assert Wx.Repo.get_by!(Wx.ListMembership, list_id: theirs, user_id: stranger.id).role == "owner"
    assert Enum.any?(Wx.Web.readable_lists(stranger), &(&1.id == theirs))
    assert {:ok, %{created: %{for: _}}} = MCP.call("create_list", %{"title" => "Mine too", "for" => stranger.name}, lone)

    # However it's made (the API too), an agent's list is its person's; the agent helps on it.
    list_id = Wx.UUIDv7.generate()
    assert {:ok, _} = Router.call("POST", "lists", %{"id" => list_id, "title" => "Through the API", "membership_id" => Wx.UUIDv7.generate()}, lone)
    roles = Wx.ListMembership |> Wx.Repo.all() |> Enum.filter(&(&1.list_id == list_id)) |> Map.new(&{&1.user_id, {&1.role, &1.status}})
    assert roles == %{stranger.id => {"owner", "accepted"}, lone.id => {"editor", "accepted"}}
    assert Enum.any?(Wx.Web.readable_lists(stranger), &(&1.id == list_id))

    # Its own Inbox, which no person sees, isn't offered to it: "Inbox" isn't somewhere only it can see.
    {:ok, %{lists: lists}} = MCP.call("lists", %{}, lone)
    refute Enum.any?(lists, & &1.inbox)
    assert {:error, "No list matching" <> _} = MCP.call("add_task", %{"list" => "Inbox", "title" => "Lost"}, lone)

    # People make lists the usual way (for is for agents).
    assert {:ok, %{created: %{id: _}}} = MCP.call("create_list", %{"title" => "Mine", "for" => "bob"}, ann)
  end

  test "the server tells assistants exactly what wx mcp does (fixtures/mcp_instructions.txt)" do
    fixture = File.read!(Path.expand("../../../fixtures/mcp_instructions.txt", __DIR__))
    assert String.trim(MCP.instructions()) == String.trim(fixture)
  end

  test "every list holds notes and links: nothing makes a to-dos-only list, not the old setting, not an older app" do
    ann = user!("ann")
    bob = user!("bob")
    house = list!(ann, "House")
    share!(ann, house, bob)
    claude = agent!(ann)
    add!(ann, house, claude)
    # Older apps may still send the old setting: it's accepted, and changes nothing.
    {:ok, _} = Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => "new_lists_mixed", "value" => "false"}, ann)

    assert {:ok, %{created: %{id: research}}} = MCP.call("create_list", %{"title" => "Research", "mixed" => false}, ann)
    assert Wx.Repo.get!(Wx.List, research).mixed
    assert {:ok, %{created: %{id: bobs}}} = MCP.call("create_list", %{"title" => "Bob's", "for" => "bob"}, claude)
    assert Wx.Repo.get!(Wx.List, bobs).mixed

    # An older app asking for a to-dos-only list (on create or later) gets a mixed one.
    id = Wx.UUIDv7.generate()
    {:ok, _} = Router.call("POST", "lists", %{"id" => id, "title" => "Old app", "mixed" => false, "membership_id" => Wx.UUIDv7.generate()}, ann)
    assert Wx.Repo.get!(Wx.List, id).mixed
    {:ok, _} = Router.call("PUT", "lists/#{id}", %{"revision" => Wx.Repo.get!(Wx.List, id).revision, "mixed" => false, "title" => "Old app!"}, ann)
    assert %{mixed: true, title: "Old app!"} = Wx.Repo.get!(Wx.List, id)

    # Items of their own in any list.
    assert {:ok, %{added: %{kind: "page"}}} = MCP.call("add_item", %{"list" => research, "kind" => "page", "title" => "Grout", "text" => "Warm greys"}, ann)
    assert {:ok, %{added: %{kind: "link", url: "https://example.com"}}} = MCP.call("add_item", %{"list" => house.id, "kind" => "link", "title" => "Example", "url" => "https://example.com"}, ann)
  end

  test "your own Claude can be assigned anywhere you are, Inbox too: assigning adds it to the list" do
    ann = user!("ann")
    bob = user!("bob")
    claude = agent!(ann)
    inbox = inbox!(ann)
    task = task!(ann, inbox, "Plan the week")

    {:ok, _} = Router.call("PUT", "tasks/#{task.id}", %{"revision" => reload(task).revision, "assignee_id" => claude.id}, ann)
    assert reload(task).assignee_id == claude.id
    assert [%{task: %{id: id}}] = AgentWork.waiting(claude)
    assert id == task.id

    # A new to-do made assigned to it, in a list it isn't on yet.
    list = list!(ann, "Garden")
    tid = Wx.UUIDv7.generate()
    assert {:ok, _} = Router.call("POST", "tasks", %{"id" => tid, "list_id" => list.id, "title" => "Plant bulbs", "assignee_id" => claude.id}, ann)
    assert Wx.Repo.get!(Wx.Task, tid).assignee_id == claude.id

    # Nobody else can drop your Claude into their lists, nor their Inbox open to other people.
    bobs = task!(bob, inbox!(bob), "Bob's")
    assert {:error, 422, _} = Router.call("PUT", "tasks/#{bobs.id}", %{"revision" => reload(bobs).revision, "assignee_id" => claude.id}, bob)
    assert {:error, 403, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => inbox.id, "email" => bob.email}, ann)

    # The web's picker offers it before it's a member.
    other = task!(ann, list!(ann, "Other"), "x")
    assert {claude.id, claude.name} in Wx.Web.task_detail(ann, other.id).assignable

    # Not in a shared folder: there only the folder's people (it would join the whole folder).
    {:ok, %{object: folder}} = Router.call("POST", "shared_folders", %{"id" => Wx.UUIDv7.generate(), "title" => "Wx", "membership_id" => Wx.UUIDv7.generate()}, ann)
    {:ok, %{object: collab}} = Router.call("POST", "lists", %{"id" => Wx.UUIDv7.generate(), "title" => "Collab", "shared_folder_id" => folder.id}, ann)
    in_folder = task!(ann, collab, "y")
    refute Enum.any?(Wx.Web.task_detail(ann, in_folder.id).assignable, fn {id, _} -> id == claude.id end)

    # Nor in a list shared on its own: its members only (Bob would see an agent nobody added).
    together = list!(ann, "Together")
    share!(ann, together, bob)
    shared_task = task!(ann, together, "z")
    ids = Enum.map(Wx.Web.task_detail(ann, shared_task.id).assignable, &elem(&1, 0))
    assert bob.id in ids
    refute claude.id in ids
  end

  test "the to-do and work queue tools come with a card (MCP Apps)" do
    # An agent: only agents are offered the work queue.
    ann = agent!(user!("ann"))
    # A client that draws MCP Apps: it said so in initialize, and sends back the session id it got (Wx.MCP.Apps).
    rpc = fn method, params -> MCP.handle(%{"jsonrpc" => "2.0", "id" => 1, "method" => method, "params" => params}, ann, session: "wxui.1").result end
    caps = %{"capabilities" => %{"extensions" => %{"io.modelcontextprotocol/ui" => %{"mimeTypes" => ["text/html;profile=mcp-app"]}}}}

    assert %{capabilities: %{extensions: %{"io.modelcontextprotocol/ui" => %{}}}} = rpc.("initialize", caps)
    tools = Map.new(rpc.("tools/list", %{}).tools, &{&1.name, &1})
    assert tools["task"]._meta.ui.resourceUri == "ui://wxnderlist/app.html"
    assert tools["work_queue"]._meta.ui.resourceUri == "ui://wxnderlist/app.html"
    refute Map.has_key?(tools["comment"], :_meta)

    assert %{resources: [%{uri: "ui://wxnderlist/app.html"}]} = rpc.("resources/list", %{})
    assert %{contents: [%{mimeType: "text/html;profile=mcp-app", text: html}]} = rpc.("resources/read", %{"uri" => "ui://wxnderlist/app.html"})
    assert html =~ "ui/initialize" and html =~ "work_queue"

    # The card reads the structured result.
    list = list!(ann, "House")
    task = task!(ann, list, "Plan the garden")
    assert %{structuredContent: %{title: "Plan the garden", id: id}} = rpc.("tools/call", %{"name" => "task", "arguments" => %{"task" => task.id}})
    assert id == task.id
  end

  test "over MCP an agent reads its work queue, claims, links its session, and hands the to-do back" do
    ann = user!("ann")
    list = list!(ann, "House")
    claude = agent!(ann)
    add!(ann, list, claude)
    task = task!(ann, list, "Plan the garden")
    assign!(ann, task, claude)

    assert {:ok, %{waiting: [%{task_id: id, trigger: trigger}]}} = MCP.call("work_queue", %{}, claude)
    assert id == task.id
    assert {:error, _} = MCP.call("work_queue", %{}, ann)
    assert {:ok, %{waiting: [_]}} = MCP.call("inbox", %{}, claude)

    assert {:ok, %{claimed: "Plan the garden"}} = MCP.call("claim", %{"task" => id, "trigger" => trigger, "session_url" => "https://claude.ai/code/abc"}, claude)
    assert {:error, "Someone else" <> _} = MCP.call("claim", %{"task" => id, "trigger" => trigger}, claude)
    assert {:ok, %{links: [%{title: "Claude session", url: "https://claude.ai/code/abc"}]}} = MCP.call("task", %{"task" => id}, claude)

    # A second session for the same to-do updates the link rather than adding one.
    {:ok, _} = AgentWork.add_session_link(claude, id, "https://claude.ai/code/def")
    assert {:ok, %{links: [%{url: "https://claude.ai/code/def"}]}} = MCP.call("task", %{"task" => id}, claude)

    assert {:ok, %{added_link: _}} = MCP.call("add_link", %{"task" => id, "url" => "https://github.com/x/y/pull/1", "title" => "Pull request"}, claude)
    assert {:ok, %{updated: _}} = MCP.call("update_task", %{"task" => id, "assignee" => "ann"}, claude)
    assert reload(task).assignee_id == ann.id
    assert {:error, "No member" <> _} = MCP.call("update_task", %{"task" => id, "assignee" => "zed"}, claude)
  end
end
