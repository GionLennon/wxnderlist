defmodule Wx.Amounts do
  @moduledoc """
  How much of an item a shopping list wants. The amount is stored beside the name (`amount`,
  short text), so "Butter" stays one item whatever the quantity.

  `split/1` takes a typed line apart: "250g Butter" and "Butter 250 g" are Butter, 250 g. A bare
  number counts only in front ("3 Eier"), so "Omega 3" keeps its name.

  `merge/2` adds up what is asked for twice: the same kind of unit is summed (g and kg, ml to l,
  pieces), the rest stands side by side ("1 Prise + 0.75 TL"), and a range stays as it is.

  The twin of WxCore's `Amounts`; both pass `fixtures/amounts.json`.
  """

  @max 60
  def max_length, do: @max

  # Spelling => {unit as shown, plural as shown}
  @units (for {words, one, many} <- [
                {~w(mg), "mg", "mg"}, {~w(g gr gramm), "g", "g"}, {~w(kg kilo), "kg", "kg"},
                {~w(ml), "ml", "ml"}, {~w(cl), "cl", "cl"}, {~w(dl), "dl", "dl"}, {~w(l liter), "l", "l"},
                {~w(tl teelöffel), "TL", "TL"}, {~w(el esslöffel), "EL", "EL"},
                {~w(tsp), "tsp", "tsp"}, {~w(tbsp), "tbsp", "tbsp"},
                {~w(prise prisen), "Prise", "Prisen"}, {~w(pinch pinches), "pinch", "pinches"},
                {~w(bund), "Bund", "Bund"}, {~w(dose dosen), "Dose", "Dosen"}, {~w(flasche flaschen), "Flasche", "Flaschen"},
                {~w(pack packung packungen päckchen pck pkg), "Pack", "Pack"}, {~w(beutel), "Beutel", "Beutel"},
                {~w(becher), "Becher", "Becher"}, {~w(glas gläser), "Glas", "Gläser"},
                {~w(zehe zehen), "Zehe", "Zehen"}, {~w(scheibe scheiben), "Scheibe", "Scheiben"},
                {~w(tasse tassen), "Tasse", "Tassen"}, {~w(cup cups), "cup", "cups"}, {~w(can cans), "can", "cans"},
                {~w(stück stk st x ×), "", ""}
              ], word <- words, into: %{}, do: {word, {one, many}})

  # Units that convert into each other: the factor to the smallest one.
  @mass %{"mg" => 0.001, "g" => 1, "kg" => 1000}
  @volume %{"ml" => 1, "cl" => 10, "dl" => 100, "l" => 1000}

  @fractions %{"½" => 0.5, "¼" => 0.25, "¾" => 0.75, "⅓" => 1 / 3, "⅔" => 2 / 3}

  @number ~S"(?:\d+\s*/\s*\d+|\d+(?:[.,]\d+)?|\d*\s?[½¼¾⅓⅔])"
  @range "#{@number}(?:\\s*[-–]\\s*#{@number})?"
  @unit_words @units |> Map.keys() |> Enum.sort_by(&(-String.length(&1))) |> Enum.map_join("|", &Regex.escape/1)
  # A unit ends where the word ends ("2 Grosspackungen" has none).
  @unit "(?:(?:#{@unit_words})(?![\\p{L}\\p{N}])\\.?)"

  defp leading, do: Regex.compile!("^(?:ca\\.?\\s*)?(#{@range})(?:\\s*(#{@unit})\\s*|\\s+)(?=\\p{L})(.+)$", "iu")
  defp trailing, do: Regex.compile!("^(.*\\p{L}.*?)(?:\\s*,\\s*|\\s+)(?:ca\\.?\\s*)?(#{@range})\\s*(#{@unit})$", "iu")
  defp single, do: Regex.compile!("^(#{@range})\\s*(#{@unit})?$", "iu")

  @doc "`{name, amount}` of a typed line; the line itself and nil when it has no amount."
  def split(text) when is_binary(text) do
    line = String.trim(text)

    cond do
      # Only an amount and no name: left as typed.
      Regex.match?(single(), line) ->
        {text, nil}

      m = Regex.run(leading(), line) ->
        [_, number, unit, name] = m
        {String.trim(name), show(number, unit)}

      m = Regex.run(trailing(), line) ->
        [_, name, number, unit] = m
        {String.trim(name), show(number, unit)}

      true ->
        {text, nil}
    end
  end

  def split(text), do: {text, nil}

  @doc "What two amounts of the same item add up to."
  def merge(old, new) do
    case {blank(old), blank(new)} do
      {nil, b} -> b
      {a, nil} -> a
      {a, b} -> (parts(a) ++ parts(b)) |> Enum.reduce([], &add/2) |> Enum.map_join(" + ", &print/1) |> String.slice(0, @max)
    end
  end

  defp blank(nil), do: nil
  defp blank(s), do: if(String.trim(s) == "", do: nil, else: String.trim(s))

  # "250 g" => {250.0, "g"}; what isn't one number stays text.
  defp parts(amount) do
    for part <- String.split(amount, " + ") do
      with [_, number | rest] <- Regex.run(single(), part),
           value when is_number(value) <- value(number) do
        {value, unit(List.first(rest))}
      else
        _ -> part
      end
    end
  end

  # Into the list so far: summed with the first part of the same kind, else at the end.
  defp add({value, unit}, parts) do
    case Enum.find_index(parts, &(is_tuple(&1) and family(elem(&1, 1)) == family(unit))) do
      nil -> parts ++ [{value, unit}]
      i -> List.update_at(parts, i, &sum(&1, {value, unit}))
    end
  end

  defp add(text, parts), do: parts ++ [text]

  defp sum({a, u}, {b, u}) when u not in ["g", "ml"], do: {a + b, u}

  defp sum({a, u}, {b, v}) do
    table = if family(u) == :mass, do: @mass, else: @volume
    total = a * table[u] + b * table[v]

    cond do
      total >= 1000 -> {total / 1000, if(family(u) == :mass, do: "kg", else: "l")}
      family(u) == :mass -> {total, "g"}
      true -> {total, "ml"}
    end
  end

  defp family(u) when is_map_key(@mass, u), do: :mass
  defp family(u) when is_map_key(@volume, u), do: :volume
  defp family(u), do: u

  # The unit as shown, in its singular ("" for pieces).
  defp unit(nil), do: ""

  defp unit(word) do
    {one, _} = Map.fetch!(@units, word |> String.downcase() |> String.trim_trailing("."))
    one
  end

  defp print({value, unit}) do
    {_, many} = Enum.find_value(@units, {unit, unit}, fn {_, {one, many}} -> one == unit && {one, many} end)
    String.trim("#{number(value)} #{if value > 1, do: many, else: unit}")
  end

  defp print(text), do: text

  # One amount, spelled the same way however it was typed.
  defp show(number, unit) do
    unit = unit(if unit in [nil, ""], do: nil, else: unit)

    case value(number) do
      nil -> String.trim("#{number |> String.split(~r/\s*[-–]\s*/u) |> Enum.map_join(" - ", &number(value(&1) || 0))} #{unit}")
      value -> print({value, unit})
    end
  end

  # nil for a range or anything else that isn't one number.
  defp value(text) do
    text = String.trim(text)

    cond do
      m = Regex.run(~r/^(\d+)\s*\/\s*([1-9]\d*)$/, text) ->
        [_, a, b] = m
        String.to_integer(a) / String.to_integer(b)

      m = Regex.run(~r/^(\d*)\s?([½¼¾⅓⅔])$/u, text) ->
        [_, whole, fraction] = m
        if(whole == "", do: 0, else: String.to_integer(whole)) + @fractions[fraction]

      Regex.match?(~r/^\d+(?:[.,]\d+)?$/, text) ->
        {value, ""} = text |> String.replace(",", ".") |> Float.parse()
        value

      true ->
        nil
    end
  end

  # At most two decimals, none that say nothing: 2, 0.75, 1.5.
  defp number(value) do
    :erlang.float_to_binary(value / 1, decimals: 2) |> String.trim_trailing("0") |> String.trim_trailing(".")
  end
end
