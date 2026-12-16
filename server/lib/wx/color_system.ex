defmodule Wx.ColorSystem do
  @moduledoc """
  The colour system, the same as WxCore's
  `ColorSystem`: a theme is a light and a dark set, each naming colours for a
  fixed list of variables; optional accents fall back along fixed chains, and a
  few colours are derived. Both implementations must reproduce
  fixtures/color-system.json (the theme builder's export) exactly.

  A set is `%{dark: boolean, values: %{"bg.raised" => "#RRGGBB", …}}`. Store
  the set, never the resolved values.
  """

  # A page's divider ("---"): the raised ground mixed toward the text, from 10% up in steps of 1%,
  # until it stands this far from the ground (WCAG contrast), on every theme and appearance.
  @page_rule_contrast 1.6

  @required ~w(bg.sunken bg.base bg.raised bg.selected border.subtle border.base border.selected
               fill.base fill.hover fill.pressed solid.base solid.hover on.solid
               fg.primary fg.secondary fg.tertiary fg.danger)

  @accents ~w(buttons navActive navIcon pills filters detailActions ribbon title due dueToday link navSelected)

  @fallback %{
    "buttons" => "fg.secondary",
    "navActive" => "buttons",
    "navIcon" => "buttons",
    "pills" => "buttons",
    "filters" => "buttons",
    "detailActions" => "buttons",
    "ribbon" => "solid.base",
    "title" => "fg.primary",
    "due" => "fg.secondary",
    "dueToday" => "due",
    "link" => "buttons",
    "navSelected" => "bg.sunken"
  }

  def required, do: @required
  def accents, do: @accents
  def variables, do: @required ++ @accents
  def fallback, do: @fallback

  @doc "A set from its mode and variables (hex upper-cased)."
  def set(dark, values), do: %{dark: dark, values: Map.new(values, fn {k, v} -> {k, String.upcase(v)} end)}

  # The variable an unset accent takes its colour from.
  defp source(id, values) do
    Stream.iterate(@fallback[id], &@fallback[&1])
    |> Enum.find(fn f -> not Map.has_key?(@fallback, f) or Map.has_key?(values, f) end)
  end

  @doc "The set with any missing required variable filled in, as the builder does once for older data."
  def complete(%{values: v} = set) do
    v =
      v
      |> put_new("bg.selected", fn x -> x["fill.base"] end)
      |> put_new("border.selected", fn x -> x["border.base"] end)
      |> put_new("solid.hover", fn x -> mix_ok(x["solid.base"], x["fg.primary"], 0.15) end)
      |> put_new("on.solid", fn x -> mark_on(x, x["solid.base"]) end)
      |> put_new("fg.danger", &danger/1)

    %{set | values: v}
  end

  defp put_new(map, key, fun), do: if(Map.has_key?(map, key), do: map, else: Map.put(map, key, fun.(map)))

  @doc "Every variable, with unset accents taken from their fallbacks."
  def resolve(%{values: values} = set) do
    done = complete(set).values
    Enum.reduce(@accents, done, fn id, acc -> Map.put_new(acc, id, done[source(id, values)]) end)
  end

  @doc "For each unset accent, the variable it resolved to."
  def fallbacks(%{values: values}), do: for(id <- @accents, not Map.has_key?(values, id), into: %{}, do: {id, source(id, values)})

  @doc "The derived colours, by their names in the fixture (`derived`)."
  def derived(set), do: derived(set, resolve(set))

  @doc "`derived/1` for a set already resolved with `resolve/1`."
  def derived(%{values: set, dark: dark}, v) do
    on = &mark_on(v, &1)
    auto = not Map.has_key?(set, "buttons")
    auto_filter = auto and not Map.has_key?(set, "filters")
    filter_on = if auto_filter, do: v["fg.secondary"], else: v["filters"]
    raised = v["bg.raised"]
    on_btn = if(auto, do: v["fg.secondary"], else: on.(v["buttons"]))

    %{
      "buttonStyle" => if(auto, do: "neutral", else: "accent"),
      "filterStyle" => if(auto_filter, do: "neutral", else: "accent"),
      "btn" => if(auto, do: v["fill.base"], else: v["buttons"]),
      "onBtn" => on_btn,
      "btnOn" => if(auto, do: v["fill.pressed"], else: v["buttons"]),
      "onBtnOn" => on_btn,
      "filterOn" => filter_on,
      "onFilterOn" => on.(filter_on),
      "onButtons" => on.(v["buttons"]),
      "onPills" => on.(v["pills"]),
      "onRibbon" => if(Map.has_key?(set, "ribbon"), do: set["on.ribbon"] || on.(v["ribbon"]), else: v["on.solid"]),
      "glass" => alpha(raised, 0.78),
      "rowDone" => alpha(raised, 0.6),
      "danger" => v["fg.danger"],
      "pillsTint" => tint(raised, v["pills"], 0.1),
      "smartChipBg" => mix(raised, v["buttons"], if(dark, do: 0.2, else: 0.12)),
      "smartRing" => alpha(v["buttons"], 0.45),
      "dropBg" => alpha(v["buttons"], 0.06),
      "fileIcon" => mix(v["fill.base"], v["buttons"], 0.1),
      "toastBg" => if(dark, do: mix(raised, "#FFFFFF", 0.86), else: mix(v["fg.primary"], "#000000", 0.35)),
      "toastFg" => if(dark, do: "#141414", else: "#FFFFFF"),
      "scrim" => alpha(v["bg.base"], 0.55),
      "widgetBg" => mix(mix(v["bg.base"], raised, 0.45), v["buttons"], if(dark, do: 0.08, else: 0.05)),
      "pageRule" => rule(raised, v["fg.primary"], @page_rule_contrast)
    }
  end

  # ── Text on colour ───────────────────────────────────────────────────────

  @doc "White, the text colour or the well, whichever reads best on `fill` (ties keep the earlier)."
  def mark_on(v, fill) do
    Enum.reduce([v["fg.primary"], v["bg.sunken"]], "#FFFFFF", fn b, a ->
      if contrast(b, fill) > contrast(a, fill), do: b, else: a
    end)
  end

  # The older danger rule, for a set without fg.danger.
  defp danger(v) do
    bg = v["bg.raised"]
    text0 = v["fg.primary"]
    dark = lum_plain(bg) < 0.4
    row = if dark, do: mix(bg, text0, 0.07), else: bg
    text = ensure(text0, row, 4.5, if(dark, do: "#FFFFFF", else: "#000000"))
    ensure(if(dark, do: "#FF7A7A", else: "#C9372C"), row, 4.5, text)
  end

  # ── Colour arithmetic, as the builder does it ────────────────────────────

  defp rgb("#" <> h), do: for(i <- [0, 2, 4], do: String.to_integer(binary_part(h, i, 2), 16) * 1.0)

  defp js_round(v), do: trunc(Float.floor(v + 0.5))

  defp hex(channels), do: "#" <> Enum.map_join(channels, fn v -> v |> js_round() |> Integer.to_string(16) |> String.upcase() |> String.pad_leading(2, "0") end)

  @doc "A straight per-channel sRGB mix."
  def mix(a, b, t), do: Enum.zip_with(rgb(a), rgb(b), fn v, w -> v + (w - v) * t end) |> hex()

  def alpha(h, a) do
    [r, g, b] = Enum.map(rgb(h), &trunc/1)
    "rgba(#{r},#{g},#{b},#{if a == trunc(a), do: trunc(a), else: Float.to_string(a)})"
  end

  defp lum_plain(h) do
    [r, g, b] = Enum.map(rgb(h), &(&1 / 255))
    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  defp lum(h, threshold) do
    [r, g, b] =
      Enum.map(rgb(h), fn v ->
        x = v / 255
        if x <= threshold, do: x / 12.92, else: :math.pow((x + 0.055) / 1.055, 2.4)
      end)

    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  defp ratio_with(a, b, threshold) do
    x = lum(a, threshold)
    y = lum(b, threshold)
    (max(x, y) + 0.05) / (min(x, y) + 0.05)
  end

  @doc "WCAG 2 contrast (0.04045 threshold: markOn and the minimums)."
  def contrast(a, b), do: ratio_with(a, b, 0.04045)

  # WCAG 2 contrast with the 0.03928 threshold (pillsTint, danger).
  defp ratio(a, b), do: ratio_with(a, b, 0.03928)

  defp ensure(col, on, target, toward) do
    Enum.find_value(0..20, String.upcase(toward), fn k ->
      m = mix(col, toward, k / 20)
      if ratio(m, on) >= target, do: m
    end)
  end

  @doc "How far a page's divider stands from the page (WCAG contrast): `pageRule`."
  def page_rule_contrast, do: @page_rule_contrast

  defp rule(base, ink, target, t \\ 0.1) do
    if t < 1 and contrast(mix(base, ink, t), base) < target, do: rule(base, ink, target, t + 0.01), else: mix(base, ink, t)
  end

  defp tint(base, ink, t) do
    if t < 0.3 and ratio(mix(base, ink, t), base) < 1.08, do: tint(base, ink, t + 0.01), else: mix(base, ink, t)
  end

  # OkLab, for completing a missing solid.hover (source.js C.mix).

  defp to_lin(v), do: if(v <= 0.04045, do: v / 12.92, else: :math.pow((v + 0.055) / 1.055, 2.4))
  defp to_gam(v), do: if(v <= 0.0031308, do: 12.92 * v, else: 1.055 * :math.pow(v, 1 / 2.4) - 0.055)
  defp cbrt(x), do: :math.pow(x, 1 / 3)

  defp lab(h) do
    [r, g, b] = Enum.map(rgb(h), &to_lin(&1 / 255))
    l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)

    [
      0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
    ]
  end

  defp linear(l_, c_, h_) do
    a = c_ * :math.cos(h_ * :math.pi() / 180)
    b = c_ * :math.sin(h_ * :math.pi() / 180)
    l = cube(l_ + 0.3963377774 * a + 0.2158037573 * b)
    m = cube(l_ - 0.1055613458 * a - 0.0638541728 * b)
    s = cube(l_ - 0.0894841775 * a - 1.291485548 * b)

    [
      4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
      -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
      -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s
    ]
  end

  defp cube(x), do: x * x * x
  defp in_gamut?(c), do: Enum.all?(c, &(&1 >= -0.0001 and &1 <= 1.0001))
  defp clamp(x), do: min(1.0, max(0.0, x))

  defp max_chroma(l, _h) when l <= 0 or l >= 1, do: 0.0

  defp max_chroma(l, h) do
    {lo, _} =
      Enum.reduce(1..18, {0.0, 0.4}, fn _, {lo, hi} ->
        mid = (lo + hi) / 2
        if in_gamut?(linear(l, mid, h)), do: {mid, hi}, else: {lo, mid}
      end)

    lo
  end

  defp color(l0, c0, h) do
    l = clamp(l0)
    c = max(0.0, c0)
    lin = linear(l, c, h)
    lin = if in_gamut?(lin), do: lin, else: linear(l, max_chroma(l, h), h)
    lin |> Enum.map(&(clamp(to_gam(clamp(&1))) * 255)) |> hex()
  end

  @doc "A mix in OkLab, pulled into sRGB by lowering chroma."
  def mix_ok(a, b, t) do
    [l1, a1, b1] = lab(a)
    [l2, a2, b2] = lab(b)
    l = l1 + (l2 - l1) * t
    aa = a1 + (a2 - a1) * t
    bb = b1 + (b2 - b1) * t
    h = :math.fmod(:math.atan2(bb, aa) * 180 / :math.pi() + 360, 360)
    color(l, :math.sqrt(aa * aa + bb * bb), h)
  end
end
