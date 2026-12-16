defmodule Wx.ThemeChoiceTest do
  @moduledoc "Choosing a theme keeps the font on screen (fixtures/theme-choice.json, shared with WxCore's ThemeChoiceTests)."
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/theme-choice.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "every case writes what the fixture says" do
    for c <- @fixture["cases"] do
      writes = Wx.Theme.settings_to_choose(c["theme"], c["font"], c["choose"]) |> Enum.map(&Tuple.to_list/1)
      assert writes == c["writes"], inspect(c)
    end
  end

  test "the font drawn is the same before and after" do
    for c <- @fixture["cases"] do
      stored = Map.merge(%{"theme" => c["theme"], "font" => c["font"]}, Map.new(Wx.Theme.settings_to_choose(c["theme"], c["font"], c["choose"])))
      font = fn s -> Wx.Theme.css(s["theme"], s["font"] || "theme") |> String.split("--font: ") |> Enum.at(1) |> String.split(";") |> hd() end
      assert font.(stored) == font.(%{"theme" => c["theme"], "font" => c["font"]}), inspect(c)
      assert Wx.Theme.get(stored["theme"]).name == Wx.Theme.get(c["choose"]).name
    end
  end
end
