defmodule Wx.TasksPositionTest do
  @moduledoc "Where a to-do goes when it's added right after another (a batch from MCP, Make a To-Do)."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Tasks

  test "right after the to-do, before the next; at the end if it's gone" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    [a, b] = for {title, p} <- [{"A", "a0"}, {"B", "a1"}], do: task!(ann, list, title, %{"position" => p})

    after_a = Tasks.position_after(list.id, a.id)
    assert after_a > a.position and after_a < b.position
    assert Tasks.position_after(list.id, b.id) > b.position
    # Gone (or another list's): at the end, not an error.
    assert Tasks.position_after(list.id, Wx.UUIDv7.generate()) > b.position
    {:ok, _} = Wx.Api.Router.call("DELETE", "tasks/#{b.id}", %{"revision" => b.revision}, ann)
    assert Tasks.position_after(list.id, b.id) > a.position
  end
end
