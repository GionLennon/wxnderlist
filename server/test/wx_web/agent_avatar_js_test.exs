defmodule WxWeb.AgentAvatarJsTest do
  @moduledoc "assets/js/agent_avatar.js draws the eyes WxCore draws: fixtures/agent-avatar.json's samples, run in node."
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/agent-avatar.json", __DIR__) |> File.read!() |> Jason.decode!()
  @module Path.expand("../../assets/js/agent_avatar.js", __DIR__)

  defp run(script) do
    node = System.find_executable("node") || flunk("node is needed for the web's JS (bin/setup-mac installs it)")
    {out, 0} = System.cmd(node, ["--input-type=module", "-e", "import * as A from #{Jason.encode!("file://" <> @module)}\n" <> script], env: [{"NODE_NO_WARNINGS", "1"}])
    Jason.decode!(out)
  end

  defp close?(got, want) do
    Enum.all?(Enum.zip(got, want), fn {g, w} -> Enum.all?(~w(cx cy halfWidth halfHeight radius), &(abs(g[&1] - w[&1]) < 0.0002)) end)
  end

  test "the eyes at the sample times, still with reduced motion or no status" do
    samples = Enum.map(@fixture["samples"], &Map.take(&1, ["status", "t"]))

    got =
      run("""
      const samples = #{Jason.encode!(samples)}
      console.log(JSON.stringify({
        samples: samples.map(s => A.eyes(s.status, s.t, false)),
        queued: A.eyes("queued", 1.515, true), working: A.eyes("working", 0.3, true), none: A.eyes(null, 2, false),
        loops: [A.QUEUED_LOOP, A.WORKING_LOOP]
      }))
      """)

    for {sample, eyes} <- Enum.zip(@fixture["samples"], got["samples"]) do
      assert close?(eyes, sample["eyes"]), "#{sample["status"]} at #{sample["t"]}: #{inspect(eyes)}"
    end

    assert close?(got["queued"], @fixture["still"]["queued"])
    assert close?(got["working"], @fixture["still"]["working"])
    assert close?(got["none"], @fixture["still"]["queued"])
    assert got["loops"] == [@fixture["loops"]["queued"], @fixture["loops"]["working"]]
  end

  test "each avatar's phase, from its agent and to-do, is WxCore's; it moves the eyes that much of a loop on" do
    cases = Enum.map(@fixture["phases"], &Map.take(&1, ["agent", "task"]))

    got =
      run("""
      const cases = #{Jason.encode!(cases)}
      console.log(JSON.stringify({
        phases: cases.map(c => A.phase(c.agent, c.task)),
        shifted: [A.eyes("queued", 0.4, false, 0.25), A.eyes("working", 0.4, false, 0.25)],
        later: [A.eyes("queued", 0.4 + 0.25 * A.QUEUED_LOOP, false), A.eyes("working", 0.4 + 0.25 * A.WORKING_LOOP, false)]
      }))
      """)

    for {c, phase} <- Enum.zip(@fixture["phases"], got["phases"]) do
      assert abs(phase - c["phase"]) < 1.0e-9, "#{c["agent"]} on #{inspect(c["task"])}: #{phase}"
    end

    for {a, b} <- Enum.zip(got["shifted"], got["later"]), do: assert(close?(a, b))
  end

  test "the eyes move only while the agent is at work now (WxCore's AgentAvatar.moves)" do
    got =
      run("""
      console.log(JSON.stringify([
        A.moves("working", 2000, 1000, false),
        A.moves("working", 2000, 2000, false),
        A.moves("working", null, 1000, false),
        A.moves("working", 2000, 1000, true),
        A.moves("queued", 2000, 1000, false),
        A.moves(null, 2000, 1000, false)
      ]))
      """)

    assert got == [true, false, false, false, false, false]
  end
end
