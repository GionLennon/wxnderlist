defmodule WxWeb.ThemePreviewTest do
  @moduledoc "The theme cards: every part where fixtures/theme-preview.json puts it, in both sizes, in the theme's own colours (the Mac and the iPhone check the same numbers in ThemePreviewTests)."
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest, only: [render_component: 2]

  @spec_json Path.expand("../../../fixtures/theme-preview.json", __DIR__) |> File.read!() |> Jason.decode!()

  defp card(opts \\ []), do: render_component(&WxWeb.ThemePreview.card/1, Keyword.merge([name: "Mint", chosen: false, appearance: "system"], opts))

  # Where each part is, from its style: {[x, y, width, height] on a wide page, the same on a narrow one}.
  defp places(html) do
    styles = fn selector -> html |> LazyHTML.from_fragment() |> LazyHTML.query(selector) |> LazyHTML.attribute("style") end

    place = fn style, prefix ->
      for side <- ~w(x y w h) do
        [_, n] = Regex.run(~r/--#{prefix}#{side}: (\d+)px/, style)
        String.to_integer(n)
      end
    end

    fn selector -> for style <- styles.(selector), do: {place.(style, "w"), place.(style, "n")} end
  end

  defp want(path) do
    for size <- ~w(mac phone) do
      b = get_in(@spec_json[size], path)
      [b["x"], b["y"], b["width"], b["height"]]
    end
    |> List.to_tuple()
  end

  test "every part is where the fixture puts it" do
    at = places(card())
    assert at.(".wx-theme-card") == [want(["card"])]
    assert at.(".wx-theme-preview") == [want(["box"])]
    assert at.("b") == [want(["title"])]
    assert at.(".wx-theme-row") == for(i <- 0..2, do: want(["rows", Access.at(i)]))
    assert at.(".wx-theme-checkbox") == List.duplicate(want(["checkbox"]), 3)
    assert at.(".wx-theme-bar") == for(i <- 0..2, do: want(["bars", Access.at(i)]))
    # The first row is starred: the ribbon and its star; the others have the plain star.
    assert at.(".wx-theme-row svg") == [want(["ribbon"]), want(["ribbon_star"]), want(["star"]), want(["star"])]
  end

  test "the numbers both sizes share, and the faint line for light and dark" do
    shared = WxWeb.ThemePreview.shared()
    for {key, n} <- @spec_json, is_number(n), key != "bar_opacity", do: assert(shared =~ "--tp-#{String.replace(key, "_", "-")}: #{n}px")
    assert shared =~ "--tp-bar-opacity: #{@spec_json["bar_opacity"]}"
    refute shared =~ "#{@spec_json["bar_opacity"]}px"
    assert shared =~ "light-dark(#{@spec_json["line"]["light"]}, #{@spec_json["line"]["dark"]})"
  end

  test "a card wears its own theme: its colours and font, light or dark as the app draws" do
    html = card()
    for mode <- ~w(light dark), do: assert(html =~ Wx.Theme.css("Mint", "theme", mode))
    assert card(appearance: "dark") =~ Wx.Theme.css("Mint", "theme", "dark")
    refute card(appearance: "dark") =~ Wx.Theme.css("Mint", "theme", "light")
  end

  test "with a font chosen, every card's title is in it; its colours stay" do
    html = card(font: "serif")
    assert html =~ Wx.Theme.css("Mint", "serif", "light")
    refute html =~ Wx.Theme.css("Mint", "theme", "light")
  end

  test "a radio button with the theme's name, ticked when it's the one" do
    assert card() =~ ~r/<input type="radio" name="value" value="Mint"/
    refute card() =~ " checked"
    assert card(chosen: true) =~ " checked"
  end
end
