defmodule Wx.ColorSystemTest do
  @moduledoc "The colour system draws exactly what the theme builder exported (fixtures/color-system.json), like WxCore's."
  use ExUnit.Case, async: true

  alias Wx.ColorSystem, as: CS

  @fixture Path.expand("../../../fixtures/color-system.json", __DIR__) |> File.read!() |> Jason.decode!()
  @added ~w(fg.danger dueToday link navSelected)

  defp modes do
    for t <- @fixture["themes"], {m, dark} <- [{"light", false}, {"dark", true}], do: {"#{t["name"]} #{m}", CS.set(dark, t[m]["set"]), t[m]}
  end

  test "the fixture's variables are ours, minus the four added since its export, with the same fallbacks" do
    assert Enum.map(@fixture["variables"], & &1["id"]) == CS.variables() -- @added

    for v <- @fixture["variables"] do
      assert v["required"] == v["id"] in CS.required(), v["id"]
      assert v["fallback"] == CS.fallback()[v["id"]], v["id"]
    end
  end

  test "every set resolves exactly, and the added accents follow their chains" do
    mismatches =
      for {name, set, mode} <- modes(), mine = CS.resolve(set), {key, expected} <- mode["resolved"], mine[key] != expected,
          do: "#{name}.#{key}: #{inspect(mine[key])} ≠ #{expected}"

    assert mismatches == []

    for {name, set, mode} <- modes() do
      assert CS.fallbacks(set) |> Map.drop(@added) == mode["fallbacks"], name
      r = CS.resolve(set)
      assert {r["dueToday"], r["link"], r["navSelected"]} == {r["due"], mode["set"]["link"] || r["buttons"], mode["set"]["navSelected"] || r["bg.sunken"]}, name
    end
  end

  test "a page's divider is clearly there on every theme, light and dark: at least 1.6:1 from the page" do
    assert CS.page_rule_contrast() == 1.6

    for {name, set, _mode} <- modes() do
      v = CS.resolve(set)
      rule = CS.derived(set)["pageRule"]
      ratio = CS.contrast(rule, v["bg.raised"])
      assert ratio >= 1.6 and ratio < 1.7, "#{name}: #{rule} on #{v["bg.raised"]} is #{ratio}"
    end
  end

  test "every derived colour matches exactly, danger included" do
    mismatches =
      for {name, set, mode} <- modes(), mine = CS.derived(set), {key, expected} <- mode["derived"], mine[key] != expected,
          do: "#{name}.#{key}: #{inspect(mine[key])} ≠ #{expected}"

    assert mismatches == []
    for {name, set, mode} <- modes(), do: assert(Map.keys(CS.derived(set)) |> Enum.sort() == Map.keys(mode["derived"]) |> Enum.sort(), name)
  end

  test "older data gets missing required variables filled as the builder does" do
    classic = Enum.find(@fixture["themes"], &(&1["id"] == "classic"))["light"]["set"]
    partial = Map.drop(classic, ~w(bg.selected border.selected solid.hover on.solid))
    done = CS.complete(CS.set(false, partial)).values
    assert done["bg.selected"] == classic["fill.base"]
    assert done["border.selected"] == classic["border.base"]
    assert done["on.solid"] == "#FFFFFF"
    # solid.base mixed 15% toward fg.primary in OkLab (source.js C.mix, run in node).
    assert done["solid.hover"] == "#C83323"
    assert CS.mix_ok("#2F6FC1", "#FFFFFF", 0.5) == "#97B7E3"
  end

  test "text on colour: white, the text colour or the well, whichever reads best" do
    v = %{"fg.primary" => "#2A2722", "bg.sunken" => "#E4E4E4"}
    assert CS.mark_on(v, "#E62E1E") == "#FFFFFF"
    assert CS.mark_on(v, "#F6AE1A") == "#2A2722"
    assert CS.mark_on(%{"fg.primary" => "#EEEAE3", "bg.sunken" => "#171615"}, "#EA3E35") == "#171615"
  end
end
