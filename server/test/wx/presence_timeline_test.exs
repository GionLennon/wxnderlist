defmodule Wx.PresenceTimelineTest do
  @moduledoc "Wx.PresenceTimeline keeps what WxCore's PresenceTimeline keeps: fixtures/presence-capsule.json's timeline and labels."
  use ExUnit.Case, async: true

  alias Wx.PresenceTimeline

  @fixture Path.expand("../../../fixtures/presence-capsule.json", __DIR__) |> File.read!() |> Jason.decode!()

  defp plain(capsules) do
    Map.new(capsules, fn {task, c} ->
      {task, %{"appeared" => c.appeared, "vanished" => c.vanished, "viewers" => Enum.map(c.viewers, &%{"user" => &1.user, "joined" => &1.joined, "left" => &1.left})}}
    end)
  end

  test "the timeline, step by step" do
    for c <- @fixture["timeline"] do
      Enum.reduce(c["steps"], %PresenceTimeline{}, fn step, t ->
        t =
          if step["prune"],
            do: PresenceTimeline.prune(t, step["t"]),
            else: PresenceTimeline.update(t, Enum.map(step["people"], &%{user_id: &1["user"], open: &1["open"]}), step["list"], step["t"])

        assert plain(t.capsules) == step["capsules"], "#{c["name"]} at #{step["t"]}"
        assert PresenceTimeline.next_prune(t) == step["next_prune"], "#{c["name"]} at #{step["t"]}: next prune"
        t
      end)
    end
  end

  test "labels" do
    for c <- @fixture["labels"], do: assert(PresenceTimeline.label(c["names"]) == c["label"])
  end
end
