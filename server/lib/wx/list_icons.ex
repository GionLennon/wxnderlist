defmodule Wx.ListIcons do
  @moduledoc """
  The icons and colours a list or folder can have, and the search that finds an icon. The data is
  fixtures/list-icons.json (written by bin/gen-list-icons from Lucide; WxCore's `ListIcons` reads the
  same data). An icon or colour is stored as its key; nil means none picked.

  `search/1` is WxCore's `ListIcons.search`: English and German words at once, no matter the
  capitals, accents or ä/ae, and a slip or two forgiven. Both pass fixtures/list-icon-search.json.
  """

  @fixture Path.expand("../../../fixtures/list-icons.json", __DIR__)
  @external_resource @fixture
  @data @fixture |> File.read!() |> Jason.decode!()

  @icons @data["icons"]
  @by_name Map.new(@icons, &{&1["name"], &1})
  @colors Map.new(@data["colors"], &{&1["key"], &1["hex"]})
  @color_names_de Map.new(@data["colors"], &{&1["key"], &1["de"]})
  @categories @data["categories"]

  def icons, do: Enum.map(@icons, & &1["name"])
  def colors, do: Enum.map(@data["colors"], & &1["key"])
  def categories, do: @categories
  @doc "The colours: key, hex and German name, in the order they're offered."
  def color_list, do: @data["colors"]
  def valid_icon?(name), do: Map.has_key?(@by_name, name)
  def valid_color?(key), do: Map.has_key?(@colors, key)

  @doc "An icon's data (name, category, title_de, path…), or nil."
  def get(name), do: Map.get(@by_name, name)

  @doc "An icon's outline: one path on a 24-unit grid, drawn with a 2-unit round stroke and no fill."
  def path(name), do: with(%{"path" => p} <- get(name), do: p)

  @doc "A colour key's colour (\"#RRGGBB\"), or nil."
  def hex(key), do: Map.get(@colors, key)

  @doc "A colour's name for people: \"Blue\", or the German one."
  def color_title(key, german?), do: if(german?, do: Map.get(@color_names_de, key, key), else: String.capitalize(key))

  @doc "An icon's name for people: \"Lamp floor\", or the German one."
  def title(name, german?) do
    case get(name) do
      nil -> name
      %{"title_de" => de} when german? -> de
      _ -> name |> String.replace("-", " ") |> String.capitalize()
    end
  end

  @doc "A category's name in English or German."
  def category_title(%{"en" => en, "de" => de}, german?), do: if(german?, do: de, else: en)

  @doc """
  Checks `:icon` and `:color` in a changeset: each is nil (none) or a known key. An empty
  string from a client clears it, like nil does.
  """
  def validate(changeset) do
    changeset
    |> Ecto.Changeset.update_change(:icon, &blank_to_nil/1)
    |> Ecto.Changeset.update_change(:color, &blank_to_nil/1)
    |> check(:icon, &valid_icon?/1)
    |> check(:color, &valid_color?/1)
  end

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(v), do: v

  defp check(changeset, field, valid?) do
    case Ecto.Changeset.get_change(changeset, field) do
      nil -> changeset
      value -> if valid?.(value), do: changeset, else: Ecto.Changeset.add_error(changeset, field, "is not one of the choices")
    end
  end

  # ── Search ────────────────────────────────────────────────────────────

  # Each icon's words and how much each kind counts, made once.
  @search_index (for {icon, order} <- Enum.with_index(@icons) do
                   fields = [
                     {String.replace(icon["name"], "-", " "), 1.0},
                     {icon["title_de"], 1.0},
                     {Enum.join(icon["keywords"], " "), 0.8},
                     {Enum.join(icon["keywords_de"], " "), 0.8},
                     {icon["name"], 1.0}
                   ]

                   {order, icon["name"], icon["category"], fields}
                 end)

  @doc "The icons (their data) that fit `query`, best first; every icon, in order, for an empty one."
  def search(query) do
    typed = words(query)

    if typed == [] do
      @icons
    else
      category_words = Map.new(@categories, fn %{"en" => en, "de" => de} -> {en, words(en) ++ words(de)} end)

      @search_index
      |> Enum.flat_map(fn {order, name, category, fields} ->
        field_words = Enum.map(fields, fn {text, weight} -> {words(text), weight} end) ++ [{Map.fetch!(category_words, category), 0.5}]

        scores =
          for word <- typed do
            for({ws, weight} <- field_words, candidate <- ws, do: score(word, candidate) * weight) |> Enum.max(fn -> 0 end)
          end

        if Enum.all?(scores, &(&1 > 0)), do: [{Enum.sum(scores), order, name}], else: []
      end)
      |> Enum.sort_by(fn {score, order, _} -> {-score, order} end)
      |> Enum.map(fn {_, _, name} -> @by_name[name] end)
    end
  end

  @doc false
  def words(text), do: text |> fold() |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)

  @doc false
  def fold(text) do
    text
    |> String.downcase()
    |> String.replace("ß", "ss")
    |> :unicode.characters_to_nfd_binary()
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.replace("ae", "a")
    |> String.replace("oe", "o")
    |> String.replace("ue", "u")
  end

  @doc false
  # How well the typed `word` fits a `candidate`: 0 for not at all (WxCore's `ListIcons.Search.score`).
  def score(word, candidate) do
    wl = String.length(word)
    cl = String.length(candidate)

    cond do
      word == candidate -> 100.0
      String.starts_with?(candidate, word) -> 80.0 - min(cl - wl, 20) * 0.5
      wl >= 3 and String.contains?(candidate, word) -> 50.0
      wl >= 4 and String.first(word) == String.first(candidate) -> slip(word, wl, candidate, cl)
      true -> 0.0
    end
  end

  defp slip(word, wl, candidate, cl) do
    allowed = if wl >= 8, do: 2, else: 1
    whole = distance(word, candidate, allowed)
    start = if cl > wl, do: distance(word, String.slice(candidate, 0, wl), allowed)
    d = Enum.min(Enum.reject([whole, start], &is_nil/1), fn -> nil end)
    if d && d <= allowed, do: 30.0 - d * 5, else: 0.0
  end

  @doc false
  # The edit distance between `a` and `b` (a letter added, dropped, changed, or two swapped), or nil when
  # it is more than `limit` (the optimal string alignment distance, as WxCore's).
  def distance(a, b, limit) do
    x = a |> String.graphemes() |> List.to_tuple()
    y = b |> String.graphemes() |> List.to_tuple()
    xn = tuple_size(x)
    yn = tuple_size(y)

    cond do
      abs(xn - yn) > limit ->
        nil

      xn == 0 or yn == 0 ->
        if max(xn, yn) <= limit, do: max(xn, yn)

      true ->
        d = osa(x, xn, y, yn)
        if d <= limit, do: d
    end
  end

  defp osa(x, xn, y, yn) do
    row0 = Map.new(0..yn, &{{0, &1}, &1})

    table =
      Enum.reduce(1..xn, row0, fn i, t ->
        t = Map.put(t, {i, 0}, i)

        Enum.reduce(1..yn, t, fn j, t ->
          cost = if elem(x, i - 1) == elem(y, j - 1), do: 0, else: 1
          best = Enum.min([t[{i - 1, j}] + 1, t[{i, j - 1}] + 1, t[{i - 1, j - 1}] + cost])

          best =
            if i > 1 and j > 1 and elem(x, i - 1) == elem(y, j - 2) and elem(x, i - 2) == elem(y, j - 1),
              do: min(best, t[{i - 2, j - 2}] + 1),
              else: best

          Map.put(t, {i, j}, best)
        end)
      end)

    table[{xn, yn}]
  end
end
