defmodule Wx.CommentText do
  @moduledoc """
  How a comment's text is drawn: links and a little inline Markdown, nothing
  block-level (new lines stay as typed). The same rule as Swift's
  `CommentText`, both checked against fixtures/comment_text.json.

  - Bare addresses (http://, https://, wx:// and wxnderlist:// (a to-do's or list's link),
    and www. which opens as https) are
    links, without the punctuation after them (a `)` stays only when it closes
    a `(` inside the address, as in Wikipedia's).
  - `[text](address)` is a link when the address is http, https, mailto, wx or wxnderlist;
    anything else stays as typed. The text may be bold, italic or code.
  - `**bold**`, `*italic*`, `_italic_` (never inside a word, so snake_case
    and 2*3*4 stay), and `` `code` `` (nothing inside is read).
  - A mark closes on its own line or not at all; whatever isn't closed stays
    as typed. @mentions are plain text.

  A span is `%{text:}` plus `bold`, `italic`, `code` and `link` when they're
  on. The spans' text joined is what shows (`plain/1`).
  """

  @doc "The comment as spans of text, each with the styles that are on."
  def spans(text) when is_binary(text) do
    text |> String.graphemes() |> List.to_tuple() |> inline(%{}, true, []) |> Enum.reverse()
  end

  def spans(nil), do: []

  @doc "What shows, without the marks: the one-line summaries draw this."
  def plain(text), do: text |> spans() |> Enum.map_join(& &1.text)

  defp inline(c, style, links, out) do
    {out, plain} = scan(c, 0, style, links, out, "")
    emit(out, plain, style)
  end

  defp scan(c, i, _style, _links, out, plain) when i >= tuple_size(c), do: {out, plain}

  defp scan(c, i, style, links, out, plain) do
    rules = [&code/4, &bold/4, &italic/4, &labelled/4, &bare/4]

    case Enum.find_value(rules, & &1.(c, i, style, links)) do
      {add, next} -> scan(c, next, style, links, out |> emit(plain, style) |> add.(), "")
      nil -> scan(c, i + 1, style, links, out, plain <> elem(c, i))
    end
  end

  defp emit(out, "", _style), do: out

  defp emit([last | rest] = out, text, style) do
    if Map.delete(last, :text) == style, do: [%{last | text: last.text <> text} | rest], else: [Map.put(style, :text, text) | out]
  end

  defp emit([], text, style), do: [Map.put(style, :text, text)]

  # `code`: nothing inside is read.
  defp code(c, i, style, _links) do
    e = elem(c, i) == "`" && closer(c, ["`"], i + 1, &(&1 > i + 1))
    if e, do: {&emit(&1, slice(c, i + 1, e), Map.put(style, :code, true)), e + 1}
  end

  # **bold**
  defp bold(c, i, style, links) do
    e =
      elem(c, i) == "*" and at(c, i + 1) == "*" and at(c, i + 2) != nil and not space?(c, i + 2) &&
        closer(c, ["*", "*"], i + 2, &(&1 > i + 2 and not space?(c, &1 - 1)))

    if e, do: {&inline(sub(c, i + 2, e), Map.put(style, :bold, true), links, &1), e + 2}
  end

  # *italic* or _italic_, never inside a word (nor a run of marks, as in __init__).
  defp italic(c, i, style, links) do
    ch = elem(c, i)
    next = at(c, i + 1)

    e =
      ch in ["*", "_"] and next != nil and next != ch and not space?(c, i + 1) and not word?(c, i - 1) and at(c, i - 1) != ch &&
        closer(c, [ch], i + 2, fn e ->
          not space?(c, e - 1) and elem(c, e - 1) != ch and not word?(c, e + 1) and at(c, e + 1) != ch
        end)

    if e, do: {&inline(sub(c, i + 1, e), Map.put(style, :italic, true), links, &1), e + 1}
  end

  # [text](address)
  defp labelled(c, i, style, true) do
    with "[" <- elem(c, i), {url, close, next} <- labelled_link(c, i) do
      {&inline(sub(c, i + 1, close), Map.put(style, :link, url), false, &1), next}
    else
      _ -> nil
    end
  end

  defp labelled(_, _, _, false), do: nil

  # A bare address (not the end of a word, a name or another address).
  defp bare(c, i, style, true) do
    with false <- word?(c, i - 1), false <- at(c, i - 1) in [".", "/", "@"], {url, e} <- bare_link(c, i) do
      {&emit(&1, slice(c, i, e), Map.put(style, :link, url)), e}
    else
      _ -> nil
    end
  end

  defp bare(_, _, _, false), do: nil

  defp labelled_link(c, i) do
    close = Enum.find(i + 1..(tuple_size(c) - 1)//1, &(elem(c, &1) == "]" or newline?(elem(c, &1))))

    with true <- close != nil and elem(c, close) == "]" and close > i + 1 and at(c, close + 1) == "(",
         k when k != nil and k > close + 2 <- address_end(c, close + 2, 0),
         url = slice(c, close + 2, k),
         true <- safe?(url) do
      {url, close, k + 1}
    else
      _ -> nil
    end
  end

  # The `)` that closes the link's `(` (parentheses inside the address may pair up); nil at a space or the end.
  defp address_end(c, k, depth) do
    case at(c, k) do
      nil -> nil
      ")" when depth == 0 -> k
      ")" -> address_end(c, k + 1, depth - 1)
      "(" -> address_end(c, k + 1, depth + 1)
      g -> if space?(g), do: nil, else: address_end(c, k + 1, depth)
    end
  end

  defp bare_link(c, i) do
    head = c |> slice(i, min(tuple_size(c), i + 13)) |> String.downcase()

    prefix =
      Enum.find_value(["https://", "http://", "wxnderlist://", "wx://", "www."], fn p ->
        String.starts_with?(head, p) && String.length(p)
      end)

    if prefix do
      e = Enum.find(i..(tuple_size(c) - 1)//1, tuple_size(c), &space?(c, &1))
      e = trim(c, i, e)

      if e - i > prefix do
        written = slice(c, i, e)
        {if(prefix == 4, do: "https://" <> written, else: written), e}
      end
    end
  end

  defp trim(c, i, e) when e > i do
    last = elem(c, e - 1)
    count = fn g -> Enum.count(i..(e - 1)//1, &(elem(c, &1) == g)) end

    cond do
      last in ~w(. , ; : ! ? " ') -> trim(c, i, e - 1)
      last == ")" and count.(")") > count.("(") -> trim(c, i, e - 1)
      last == "]" and count.("]") > count.("[") -> trim(c, i, e - 1)
      true -> e
    end
  end

  defp trim(_, _, e), do: e

  # The first `mark` from `start` on the same line that `valid` accepts.
  defp closer(c, mark, start, valid) do
    n = length(mark)

    Enum.reduce_while(start..(tuple_size(c) - n)//1, nil, fn k, _ ->
      cond do
        newline?(elem(c, k)) -> {:halt, nil}
        Enum.all?(Enum.with_index(mark), fn {m, j} -> elem(c, k + j) == m end) and valid.(k) -> {:halt, k}
        true -> {:cont, nil}
      end
    end)
  end

  defp at(c, k) when k >= 0 and k < tuple_size(c), do: elem(c, k)
  defp at(_, _), do: nil

  defp slice(c, from, to), do: Enum.map_join(from..(to - 1)//1, &elem(c, &1))
  defp sub(c, from, to), do: from..(to - 1)//1 |> Enum.map(&elem(c, &1)) |> List.to_tuple()

  defp word?(c, k), do: (g = at(c, k)) != nil and String.match?(g, ~r/\A[\p{L}\p{N}]/u)
  defp space?(c, k) when is_tuple(c), do: space?(at(c, k))
  defp space?(nil), do: false
  defp space?(g), do: String.match?(g, ~r/\A\s+\z/u)
  defp newline?(g), do: g in ["\n", "\r\n", "\r"]

  @doc "Only http, https, mailto, wx and wxnderlist addresses are links."
  def safe?(url) do
    lower = String.downcase(url)
    String.starts_with?(lower, ["http://", "https://", "mailto:", "wx://", "wxnderlist://"])
  end

  @doc """
  Where a link opens on the web: a to-do's or list's link (wx://…) as its page in the web app
  (`{path, :here}`), nil for any other wx:// link; every other address as it is, in a new tab
  (`{url, :new_tab}`).
  """
  def web_href(link) do
    lower = String.downcase(link)

    cond do
      not String.starts_with?(lower, ["wx://", "wxnderlist://"]) ->
        {link, :new_tab}

      String.match?(lower, ~r{\Awx(nderlist)?://task/}) ->
        here(Wx.TaskLink.id(link), &Wx.TaskLink.web_path/1)

      String.match?(lower, ~r{\Awx(nderlist)?://list/}) ->
        here(Wx.ListLink.id(link), &Wx.ListLink.web_path/1)

      true ->
        nil
    end
  end

  defp here(nil, _path), do: nil
  defp here(id, path), do: {path.(id), :here}
end
