defmodule Wx.MentionTest do
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/mentions.json", __DIR__) |> File.read!() |> Jason.decode!()

  for c <- @fixture["cases"] do
    @c c
    test "mention: #{c["input"]}" do
      names = @fixture["members"]
      {title, index} = Wx.Mention.extract(@c["input"], names)
      assert title == @c["title"]
      assert (index && Enum.at(names, index)) == @c["assignee"]
    end
  end

  @comments Path.expand("../../../fixtures/comment_mentions.json", __DIR__) |> File.read!() |> Jason.decode!()

  for c <- @comments["cases"] do
    @c c
    test "comment mentions: #{c["text"]}" do
      names = @comments["members"]
      assert Enum.map(Wx.Mention.in_comment(@c["text"], names), &Enum.at(names, &1)) == @c["mentioned"]
    end
  end
end
