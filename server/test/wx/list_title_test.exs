defmodule Wx.ListTitleTest do
  @moduledoc "A list titled with an emoji first shows it as its icon: the same cases as WxCore (fixtures/list_titles.json)."
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/list_titles.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "every case in the shared fixture" do
    for c <- @fixture["cases"] do
      assert Wx.ListTitle.split(c["title"]) == {c["emoji"], c["name"]}, c["title"]
    end
  end
end
