defmodule Wx.PageKeysTest do
  @moduledoc """
  A selection across blocks on the page, as WxCore has it (PageKeys.deleting, PageFlat):
  fixtures/pages.json `keys` (the cases with ‖) and fixtures/page_selection.json.
  """
  use ExUnit.Case, async: true

  alias Wx.PageKeys

  @fixtures Path.expand("../../../fixtures", __DIR__)
  @keys (@fixtures <> "/pages.json") |> File.read!() |> Jason.decode!() |> Map.fetch!("keys") |> Enum.filter(&String.contains?(Enum.join(&1["page"]), "‖"))
  @selection (@fixtures <> "/page_selection.json") |> File.read!() |> Jason.decode!() |> Map.fetch!("cases")

  @styles %{"¶" => nil, "#" => "heading", "##" => "subheading", "-" => "bullet", "1." => "number", ">" => "quote"}

  test "the fixtures have selection cases" do
    assert length(@keys) >= 5
    assert length(@selection) >= 10
  end

  for c <- @keys do
    @c c
    test "keys: #{c["name"]}" do
      {lines, a, b} = parse(@c["page"])
      [key] = @c["keys"]
      assert key in ["backspace", "delete"]

      case PageKeys.deleting(lines, a, b) do
        :plain ->
          assert @c["plain"] == true
          assert render(lines, a) == render(elem(parse(@c["after"]), 0), elem(parse(@c["after"]), 1))

        {:changed, out, caret} ->
          refute @c["plain"]
          {want, want_caret, _} = parse(@c["after"])
          assert render(out, caret) == render(want, want_caret)
          assert deleted(lines, out) == Enum.sort(Enum.map(@c["deleted"] || [], &("row-" <> &1)))
      end
    end
  end

  for c <- @selection do
    @c c
    test "selection: #{c["name"]}" do
      {lines, a, b} = parse(@c["page"])

      case @c["do"] do
        "copy" ->
          assert PageKeys.markdown(lines, a, b, %{subtasks: [], files: [], links: []}) == @c["markdown"]

        action ->
          text =
            case action do
              "backspace" -> ""
              "return" -> "\n"
              "type:" <> c -> c
              "paste:" <> t -> t
            end

          {out, caret} = PageKeys.replace(lines, a, b, text)
          {want, want_caret, _} = parse(@c["after"])
          assert render(out, caret) == render(want, want_caret)
          assert deleted(lines, out) == Enum.sort(Enum.map(@c["deleted"] || [], &("row-" <> &1)))
      end
    end
  end

  test "lines from a page's blocks and back" do
    blocks = [
      %{"id" => "a", "kind" => "text", "text" => "Intro\nSecond", "marks" => [%{"name" => "bold", "start" => 6, "end" => 9}]},
      %{"id" => "s", "kind" => "subtask", "ref" => "s1"},
      %{"id" => "d", "kind" => "divider"},
      %{"id" => "b", "kind" => "text", "text" => "One\nTwo", "style" => "bullet"}
    ]

    children = %{subtasks: [%{id: "s1", title: "Pack", completed: true, position: "a"}], files: [], links: []}
    lines = PageKeys.lines(blocks, children)
    assert Enum.map(lines, & &1.text) == ["Intro", "Second", "Pack", "", "One", "Two"]
    assert Enum.at(lines, 1).marks == [{"bold", 0, 3}]
    assert Enum.at(lines, 2).done
    assert PageKeys.blocks(lines) == blocks
    assert PageKeys.caret(lines, "a", 8) == {1, 2}
    assert PageKeys.caret(lines, "a", 5) == {0, 5}
    assert PageKeys.offset(lines, {5, 1}) == {"b", 5}
  end

  test "offsets are UTF-16, as the browser counts" do
    line = PageKeys.line("a", "text", text: "a😀b")
    assert PageKeys.line_length(line) == 4
    {:changed, [out], _} = PageKeys.deleting([line, PageKeys.line("d", "divider"), PageKeys.line("b", "text", text: "c")], {0, 3}, {2, 0})
    assert out.text == "a😀c"
  end

  # ── The fixtures' lines ──

  # "<block> <mark> <text>": `|` the caret (a selection's start), `‖` its end, `{bold 4-6}` marks.
  defp parse(raw) do
    {lines, {a, b}} =
      raw
      |> Enum.with_index()
      |> Enum.map_reduce({{0, 0}, nil}, fn {s, i}, {a, b} ->
        {s, marks} = take_marks(s, [])
        [block, rest] = String.split(s, " ", parts: 2)
        bare = String.replace(rest, ["|", "‖"], "")

        if bare in ["---", "link", "file"] do
          at = fn m -> if String.starts_with?(rest, m), do: 0, else: 1 end
          a = if String.contains?(rest, "|"), do: {i, at.("|")}, else: a
          b = if String.contains?(rest, "‖"), do: {i, at.("‖")}, else: b
          kind = %{"---" => "divider", "link" => "link", "file" => "file"}[bare]
          {PageKeys.line(block, kind, ref: if(kind != "divider", do: "row-" <> block)), {a, b}}
        else
          {kind, mark, text} =
            case rest do
              "[ ] " <> t -> {"subtask", false, t}
              "[x] " <> t -> {"subtask", true, t}
              _ -> [m | t] = String.split(rest, " ", parts: 2)
                   {"text", m, Enum.join(t)}
            end

          {text, a} = take_marker(text, "|", i, a)
          {text, b} = take_marker(text, "‖", i, b)

          line =
            if kind == "subtask",
              do: PageKeys.line(block, "subtask", ref: "row-" <> block, text: text, done: mark),
              else: PageKeys.line(block, "text", text: text, style: Map.fetch!(@styles, mark), marks: marks)

          {line, {a, b}}
        end
      end)

    {lines, a, b}
  end

  defp take_marks(s, marks) do
    case Regex.run(~r/ \{(\w+) (\d+)-(\d+)\}$/, s, return: :index) do
      [{at, _} | _] ->
        [_, name, from, to] = Regex.run(~r/ \{(\w+) (\d+)-(\d+)\}$/, s)
        take_marks(binary_part(s, 0, at), [{name, String.to_integer(from), String.to_integer(to)} | marks])

      nil ->
        {s, marks}
    end
  end

  defp take_marker(text, marker, i, was) do
    case String.split(text, marker, parts: 2) do
      [before, after_] -> {before <> after_, {i, PageKeys.u16(before)}}
      [_] -> {text, was}
    end
  end

  # Lines with blocks and rows named by where they first appear, the caret drawn in.
  defp render(lines, {cl, co}) do
    {out, _} =
      lines
      |> Enum.with_index()
      |> Enum.map_reduce(%{}, fn {l, i}, names ->
        names = Map.put_new(names, l.block, "b#{map_size(names) + 1}")
        name = names[l.block]

        text =
          if i == cl do
            {x, y} = PageKeys.split_u16(l.text, co)
            x <> "|" <> y
          else
            l.text
          end

        marks = Enum.map_join(l.marks, fn {n, s, e} -> " {#{n} #{s}-#{e}}" end)

        line =
          case l.kind do
            "subtask" -> "#{name} #{if l.done, do: "[x]", else: "[ ]"} #{text}"
            "text" -> "#{name} #{l.style || "¶"} #{text}#{marks}"
            kind -> "#{name} #{kind}"
          end

        {line, names}
      end)

    out
  end

  defp deleted(old, new), do: PageKeys.removed_rows(old, new) |> Enum.map(&elem(&1, 1)) |> Enum.sort()
end
