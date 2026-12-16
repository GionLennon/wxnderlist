defmodule Wx.CommentTextTest do
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/comment_text.json", __DIR__) |> File.read!() |> Jason.decode!()

  # Atom keys to the fixture's string keys.
  defp shape(spans), do: Enum.map(spans, fn s -> Map.new(s, fn {k, v} -> {to_string(k), v} end) end)

  for c <- @fixture["cases"] do
    @c c
    test "comment text: #{c["name"]}" do
      assert shape(Wx.CommentText.spans(@c["text"])) == @c["spans"]
      assert Wx.CommentText.plain(@c["text"]) == @c["plain"]
      assert Enum.map_join(@c["spans"], & &1["text"]) == @c["plain"]
    end
  end

  test "no comment has no spans" do
    assert Wx.CommentText.spans(nil) == []
    assert Wx.CommentText.plain(nil) == ""
  end
end
