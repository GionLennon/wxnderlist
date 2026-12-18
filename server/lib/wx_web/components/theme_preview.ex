defmodule WxWeb.ThemePreview do
  @moduledoc """
  The theme cards in Settings ▸ Appearance: each theme as a small list in its own colours, its
  title in the chosen font (or the theme's own), its name under it, as radio buttons (WxCore's `ThemePreview`; the numbers are
  fixtures/theme-preview.json's, read at compile time).

  Every part carries both places, the wide page's (`--wx-*`, the Mac's size) and the narrow one's
  (`--nx-*`, the iPhone's); app.css picks one by the room there is.
  """
  use Phoenix.Component

  @fixture Path.expand("../../../../fixtures/theme-preview.json", __DIR__)
  @external_resource @fixture
  @spec_json @fixture |> File.read!() |> Jason.decode!()

  def spec, do: @spec_json

  attr :name, :string, required: true, doc: "The theme's name."
  attr :chosen, :boolean, required: true
  attr :font, :string, default: "theme", doc: "The font setting: theme (each theme's own) or a font's name."
  attr :appearance, :string, required: true, doc: "system, light or dark: the colours the app draws in."

  def card(assigns) do
    assigns = assign(assigns, id: id(assigns.name), spec: @spec_json)

    ~H"""
    <label class="wx-theme-card" id={@id} style={box("card")}>
      <%!-- Built only from the built-in themes: safe unescaped. --%>
      <style><%= Phoenix.HTML.raw(Wx.Theme.stylesheet("##{@id} .wx-theme-preview", @name, @font, @appearance)) %></style>
      <input type="radio" name="value" value={@name} checked={@chosen} aria-label={@name} class="wx-hidden-input" />
      <span class="wx-theme-preview" style={box("box")} aria-hidden="true">
        <b style={box("title")}>Groceries</b>
        <span :for={i <- 0..2} class="wx-theme-row" style={box(["rows", i])}>
          <i class="wx-theme-checkbox" style={box("checkbox")}></i>
          <i class="wx-theme-bar" style={box(["bars", i])}></i>
          <svg :if={i == 0} style={box("ribbon")} viewBox="0 0 24 39" preserveAspectRatio="none">
            <path fill="var(--ribbon)" d="M0 1C0 0 .5 0 1 0L23 0C23.5 0 24 0 24 1L24 37C24 38.3333 23.3833 38.7433 22.15 38.23L12 34 1.85 38.23C.616667 38.7433 0 38.3333 0 37Z" />
          </svg>
          <.star box={if i == 0, do: "ribbon_star", else: "star"} color={if i == 0, do: "var(--on-ribbon)", else: "var(--fill-base)"} />
        </span>
      </span>
      <span class="wx-theme-name">{@name}</span>
    </label>
    """
  end

  attr :box, :string, required: true
  attr :color, :string, required: true

  # The row's star (WxWeb.AppLive): a 24 grid, its outline 1.8.
  defp star(assigns) do
    ~H"""
    <svg style={box(@box)} viewBox="0 0 24 24">
      <path fill={@color} stroke={@color} stroke-width={if @box == "star", do: "1.8", else: "1.5"} stroke-linejoin="round" d="M12 2.8L14.8 8.6 21.1 9.5 16.5 13.9 17.6 20.2 12 17.2 6.4 20.2 7.5 13.9 2.9 9.5 9.2 8.6Z" />
    </svg>
    """
  end

  def id(name), do: "theme-" <> Wx.Theme.get(name).id

  @doc "The numbers that are the same in both sizes, for the cards' container."
  def shared do
    for({key, n} <- @spec_json, is_number(n), do: "--tp-#{String.replace(key, "_", "-")}: #{n}#{unless key == "bar_opacity", do: "px"}")
    |> Enum.concat(["--tp-line: light-dark(#{@spec_json["line"]["light"]}, #{@spec_json["line"]["dark"]})"])
    |> Enum.join("; ")
  end

  # A part's place and size in both sizes, as custom properties.
  defp box(path) do
    for {prefix, size} <- [{"w", "mac"}, {"n", "phone"}], {letter, side} <- [{"x", "x"}, {"y", "y"}, {"w", "width"}, {"h", "height"}] do
      "--#{prefix}#{letter}: #{get_in(@spec_json[size], steps(path))[side]}px"
    end
    |> Enum.join("; ")
  end

  defp steps([key, i]), do: [key, Access.at(i)]
  defp steps(key), do: [key]
end
