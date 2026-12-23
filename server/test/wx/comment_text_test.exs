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

  test "on the web a to-do's or list's link opens its page here; other addresses in a new tab" do
    id = "0190f1a2-3b4c-7d5e-8f60-71829304a5b0"
    assert Wx.CommentText.web_href("wx://task/" <> id) == {"/app/tasks/" <> id, :here}
    assert Wx.CommentText.web_href("wxnderlist://list/" <> id) == {"/app/lists/" <> id, :here}
    assert Wx.CommentText.web_href("wx://file/" <> id) == nil
    assert Wx.CommentText.web_href("wx://task/not-an-id") == nil
    assert Wx.CommentText.web_href("https://example.com") == {"https://example.com", :new_tab}
  end

  test "no comment has no spans" do
    assert Wx.CommentText.spans(nil) == []
    assert Wx.CommentText.plain(nil) == ""
  end
end
