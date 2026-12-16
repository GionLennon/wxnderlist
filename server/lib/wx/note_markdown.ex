defmodule Wx.NoteMarkdown do
  @moduledoc """
  How a note's Markdown is drawn when you're not editing it: one block per
  line, with bold, italic, code and links inside. The same rule as Swift's
  `NoteMarkdown`, checked by both against fixtures/note_markdown.json.

  Blocks are maps: `%{kind:, line:, indent:, spans:}` plus `level` (headings),
  `checked` (checklist items) and `number` (numbered items). A span is
  `%{text:}` plus `bold`, `italic`, `code` and `link` when they're on.
  """

  def blocks(text) do
    text
    |> String.split("\n")
    |> Enum.map(&String.trim_trailing(&1, "\r"))
    |> Enum.with_index()
    |> walk([])
    |> drop_trailing_blank()
  end

  defp walk([], acc), do: Enum.reverse(acc)

  defp walk([{raw, i} | rest], acc) do
    stripped = trim_indent(raw)

    cond do
      String.starts_with?(stripped, "```") ->
        {body, after_fence} = Enum.split_while(rest, fn {l, _} -> not String.starts_with?(trim_indent(l), "```") end)
        code = body |> Enum.map(&elem(&1, 0)) |> Enum.join("\n")
        block = %{kind: "code", line: i, indent: 0, spans: [%{text: code, code: true}]}
        walk(Enum.drop(after_fence, 1), [block | acc])

      stripped == "" ->
        acc = if acc != [] and hd(acc).kind != "blank", do: [%{kind: "blank", line: i, indent: 0, spans: []} | acc], else: acc
        walk(rest, acc)

      true ->
        walk(rest, [line_block(raw, stripped, i) | acc])
    end
  end

  defp trim_indent(line), do: Regex.replace(~r/\A[ \t]+/, line, "")

  defp indent(raw) do
    raw
    |> String.graphemes()
    |> Enum.take_while(&(&1 in [" ", "\t"]))
    |> Enum.map(&if(&1 == "\t", do: 2, else: 1))
    |> Enum.sum()
    |> div(2)
  end

  defp line_block(raw, stripped, i) do
    base = %{kind: "paragraph", line: i, indent: indent(raw)}

    {block, content} =
      cond do
        m = Regex.run(~r/\A(#+) (.*)\z/u, stripped) ->
          [_, hashes, rest] = m
          {Map.merge(base, %{kind: "heading", level: min(3, String.length(hashes))}), rest}

        m = Regex.run(~r/\A[-*] \[([ xX])\] (.*)\z/u, stripped) ->
          [_, box, rest] = m
          {Map.merge(base, %{kind: "check", checked: box != " "}), rest}

        m = Regex.run(~r/\A[-*+] (.*)\z/u, stripped) ->
          {%{base | kind: "bullet"}, Enum.at(m, 1)}

        m = Regex.run(~r/\A(\d+)[.)] (.*)\z/u, stripped) ->
          [_, n, rest] = m
          {Map.merge(base, %{kind: "number", number: n}), rest}

        m = Regex.run(~r/\A>[ \t]?(.*)\z/u, stripped) ->
          {%{base | kind: "quote"}, Enum.at(m, 1)}

        true ->
          {base, stripped}
      end

    Map.put(block, :spans, spans(content))
  end

  defp drop_trailing_blank(blocks) do
    case List.last(blocks) do
      %{kind: "blank"} -> List.delete_at(blocks, -1)
      _ -> blocks
    end
  end

  @doc "Checks or unchecks the checklist item on `line` (nothing else changes)."
  def toggle(text, line) do
    lines = String.split(text, "\n")

    case Enum.at(lines, line) do
      nil ->
        text

      l ->
        case Regex.run(~r/\A([ \t]*[-*] \[)([ xX])(\] )/u, l, return: :index) do
          [_, _, {at, 1} | _] ->
            box = if binary_part(l, at, 1) == " ", do: "x", else: " "
            new = binary_part(l, 0, at) <> box <> binary_part(l, at + 1, byte_size(l) - at - 1)
            lines |> List.replace_at(line, new) |> Enum.join("\n")

          _ ->
            text
        end
    end
  end

  # Inline

  def spans(text) do
    text |> String.graphemes() |> List.to_tuple() |> inline(%{}, []) |> Enum.reverse()
  end

  defp inline(c, style, out) do
    {out, plain} = scan(c, 0, style, out, "")
    emit(out, plain, style)
  end

  defp at(c, k) when k >= 0 and k < tuple_size(c), do: elem(c, k)
  defp at(_, _), do: nil

  defp slice(c, from, to), do: Enum.map_join(from..(to - 1)//1, &elem(c, &1))

  defp find(c, target, from) do
    n = length(target)
    Enum.find(from..(tuple_size(c) - n)//1, fn k -> Enum.all?(Enum.with_index(target), fn {t, j} -> elem(c, k + j) == t end) end)
  end

  defp word?(c, k), do: (g = at(c, k)) != nil and String.match?(g, ~r/\A[\p{L}\p{N}]/u)
  defp space?(g), do: g != nil and String.match?(g, ~r/\A\s\z/u)

  defp emit(out, "", _style), do: out

  defp emit([%{} = last | rest] = out, text, style) do
    if Map.delete(last, :text) == style, do: [%{last | text: last.text <> text} | rest], else: [Map.put(style, :text, text) | out]
  end

  defp emit([], text, style), do: [Map.put(style, :text, text)]

  defp scan(c, i, _style, out, plain) when i >= tuple_size(c), do: {out, plain}

  defp scan(c, i, style, out, plain) do
    ch = elem(c, i)

    # Each rule gives nil, or {a function that adds its spans, where to carry on}.
    case Enum.find_value([&code/3, &bold/3, &italic/3, &link/3, &bare/3], & &1.(c, i, style)) do
      {add, next} ->
        out = out |> emit(plain, style) |> add.()
        scan(c, next, style, out, "")

      nil ->
        scan(c, i + 1, style, out, plain <> ch)
    end
  end

  defp code(c, i, style) do
    e = elem(c, i) == "`" && find(c, ["`"], i + 1)
    if e && e > i + 1, do: {&emit(&1, slice(c, i + 1, e), Map.put(style, :code, true)), e + 1}
  end

  defp bold(c, i, style) do
    e = elem(c, i) == "*" && at(c, i + 1) == "*" && find(c, ["*", "*"], i + 2)
    if e && e > i + 2, do: {&inline(sub(c, i + 2, e), Map.put(style, :bold, true), &1), e + 2}
  end

  defp italic(c, i, style) do
    e = italic_end(c, i, elem(c, i))
    if e, do: {&inline(sub(c, i + 1, e), Map.put(style, :italic, true), &1), e + 1}
  end

  defp link(c, i, style) do
    with "[" <- elem(c, i), {label, url, next} <- labelled_link(c, i) do
      {&emit(&1, label, Map.put(style, :link, url)), next}
    else
      _ -> nil
    end
  end

  defp bare(c, i, style) do
    with "h" <- elem(c, i), false <- word?(c, i - 1), {url, next} <- bare_link(c, i) do
      {&emit(&1, url, Map.put(style, :link, url)), next}
    else
      _ -> nil
    end
  end

  defp sub(c, from, to), do: from..(to - 1)//1 |> Enum.map(&elem(c, &1)) |> List.to_tuple()

  defp italic_end(c, i, ch) when ch in ["*", "_"] do
    with next when next != nil <- at(c, i + 1),
         false <- space?(next),
         false <- ch == "_" and word?(c, i - 1),
         end_ when end_ != nil and end_ > i + 1 <- find(c, [ch], i + 1),
         false <- space?(elem(c, end_ - 1)),
         false <- ch == "_" and word?(c, end_ + 1) do
      end_
    else
      _ -> nil
    end
  end

  defp italic_end(_, _, _), do: nil

  defp labelled_link(c, i) do
    with close when close != nil and close > i + 1 <- find(c, ["]"], i + 1),
         "(" <- at(c, close + 1),
         paren when paren != nil <- find(c, [")"], close + 2),
         url = slice(c, close + 2, paren),
         true <- safe?(url) and not String.match?(url, ~r/\s/u) do
      {slice(c, i + 1, close), url, paren + 1}
    else
      _ -> nil
    end
  end

  defp bare_link(c, i) do
    rest = slice(c, i, min(tuple_size(c), i + 8))

    if String.starts_with?(rest, "http://") or String.starts_with?(rest, "https://") do
      end_ = Enum.find(i..(tuple_size(c) - 1)//1, tuple_size(c), &space?(elem(c, &1)))
      end_ = trim_punctuation(c, i, end_)
      url = slice(c, i, end_)
      if String.ends_with?(url, "://"), do: nil, else: {url, end_}
    end
  end

  defp trim_punctuation(c, i, end_) do
    if end_ > i and elem(c, end_ - 1) in ~w(. , ; : ! ? \) " '), do: trim_punctuation(c, i, end_ - 1), else: end_
  end

  def safe?(url) do
    lower = String.downcase(url)
    String.starts_with?(lower, ["http://", "https://", "mailto:"])
  end
end
