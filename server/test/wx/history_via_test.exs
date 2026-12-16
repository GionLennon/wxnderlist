defmodule Wx.HistoryViaTest do
  use Wx.DataCase, async: true
  import Wx.SyncHelpers
  alias Wx.History

  defp mcp(user, title, task) do
    Wx.MCP.handle(%{"jsonrpc" => "2.0", "id" => 1, "method" => "tools/call", "params" => %{"name" => "update_task", "arguments" => %{"task" => task.id, "title" => title}}}, user)
  end

  test "what an assistant does as you says [agent]; what you do doesn't" do
    ann = user!("ann")
    task = task!(ann, list!(ann, "Trip"), "Pack")
    %{result: result} = mcp(ann, "Pack bags", task)
    refute result[:isError], inspect(result)
    # Your own edit right after stays separate, under your own name.
    {:ok, _} = Wx.Api.Router.call("PUT", "tasks/#{task.id}", %{"revision" => reload(task).revision, "title" => "Pack the bags"}, ann)
    {:ok, entries} = History.for_task(ann, task.id)
    assert Enum.map(Enum.filter(entries, &(&1.action == "updated")), & &1.actor) == ["ann", "ann [agent]"]
  end

  test "an agent that's a member keeps its own name" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    task = task!(ann, list, "Pack")
    {:ok, %{agent: claude}} = Wx.Agents.create(ann, "Claude")
    {:ok, _} = Wx.Api.Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => claude.id}, ann)
    %{result: result} = mcp(claude, "Pack bags", task)
    refute result[:isError], inspect(result)
    {:ok, entries} = History.for_task(ann, task.id)
    assert Enum.any?(entries, &(&1.actor == claude.name))
    refute Enum.any?(entries, &(&1.actor =~ "[agent]"))
  end
end
