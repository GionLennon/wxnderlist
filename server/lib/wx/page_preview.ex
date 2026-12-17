defmodule Wx.PagePreview do
  @moduledoc """
  What a page item's mark shows of its page (WxCore `PagePreview`; fixtures/page_preview.json).

  Four lines in the checkbox's colour in an 18 box, and over them, in the text colour: the title
  as one bar (2/5 of its characters, 4 to 18), then bars for the page's first three lines,
  worked out from its `plain_text`. Each line is
  `%{bars: [{x, width}], dim: boolean}` in the box's units.
  """

  @widths [18, 18, 18, 13]

  def widths, do: @widths

  @doc "The bars of each of the four lines (always four; a bare line has none)."
  def lines(plain_text, title) do
    title = String.trim(title || "")
    texts = (plain_text || "") |> String.split(~r/\R/) |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
    texts = if List.first(texts) == title, do: tl(texts), else: texts
    [_ | page] = @widths

    page =
      page
      |> Enum.with_index()
      |> Enum.map(fn {width, i} -> if t = Enum.at(texts, i), do: line(t, width), else: bare() end)

    [solid(max(4, div(4 * String.length(title) + 5, 10)), 18) | page]
  end

  defp bare, do: %{bars: [], dim: false}
  defp solid(length, width), do: %{bars: [{0, min(width, length)}], dim: false}

  defp line("# " <> rest, width), do: solid(max(4, String.length(rest)), width)
  defp line("## " <> rest, width), do: solid(max(4, String.length(rest)), width)
  defp line("http://" <> _, width), do: solid(9, width)
  defp line("https://" <> _, width), do: solid(9, width)
  defp line("---", _width), do: bare()
  defp line("[ ] " <> rest, width), do: %{bars: [{0, 2} | words(rest, 4, width)], dim: false}
  defp line("[x] " <> rest, width), do: %{bars: [{0, 2} | words(rest, 4, width)], dim: true}
  defp line("- " <> rest, width), do: %{bars: [{0, 2} | words(rest, 4, width)], dim: false}
  defp line("> " <> rest, width), do: %{bars: words(rest, 3, width), dim: false}

  defp line(text, width) do
    case Regex.run(~r/^[0-9]+\. (.*)$/s, text) do
      [_, rest] -> %{bars: [{0, 2} | words(rest, 4, width)], dim: false}
      nil -> %{bars: words(text, 0, width), dim: false}
    end
  end

  defp words(text, start, width) do
    text
    |> String.split()
    |> Enum.reduce_while({[], start}, fn word, {bars, x} ->
      length = word |> String.length() |> max(3) |> min(10)
      length = if x + length > width, do: width - x, else: length
      if length < 3, do: {:halt, {bars, x}}, else: {:cont, {[{x, length} | bars], x + length + 2}}
    end)
    |> elem(0)
    |> Enum.reverse()
  end
end
