defmodule Wx.StartingPlaceTest do
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/starting_place.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "a new account starts where its to-dos are (fixtures/starting_place.json, as WxCore)" do
    for c <- @fixture["cases"] do
      lists = Enum.map(c["lists"], &%{id: &1["id"], is_inbox: &1["is_inbox"], open: &1["open"]})
      assert Wx.StartingPlace.for_new_account(lists) == c["expect"], c["name"]
    end
  end
end
