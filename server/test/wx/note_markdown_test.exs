defmodule Wx.NoteMarkdownTest do
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/note_markdown.json", __DIR__) |> File.read!() |> Jason.decode!()

  # Atom keys to the fixture's string keys.
  defp shape(value) when is_map(value), do: Map.new(value, fn {k, v} -> {to_string(k), shape(v)} end)
  defp shape(value) when is_list(value), do: Enum.map(value, &shape/1)
  defp shape(value), do: value

  for c <- @fixture["cases"] do
    @c c
    test "note markdown: #{c["name"]}" do
      assert shape(Wx.NoteMarkdown.blocks(@c["text"])) == @c["blocks"]
    end
  end

  test "toggle checks only that line" do
    text = "# Trip\n- [ ] socks\n  * [X] hat\nnotes"
    assert Wx.NoteMarkdown.toggle(text, 1) == "# Trip\n- [x] socks\n  * [X] hat\nnotes"
    assert Wx.NoteMarkdown.toggle(text, 2) == "# Trip\n- [ ] socks\n  * [ ] hat\nnotes"
    assert Wx.NoteMarkdown.toggle(text, 0) == text
    assert Wx.NoteMarkdown.toggle(text, 9) == text
  end
end
