defmodule Wx.AmountsTest do
  use ExUnit.Case, async: true

  @fixtures "../../../fixtures/amounts.json" |> Path.expand(__DIR__) |> File.read!() |> Jason.decode!()

  test "a typed line is taken apart" do
    for %{"text" => text, "name" => name, "amount" => amount} <- @fixtures["split"],
        do: assert({text, Wx.Amounts.split(text)} == {text, {name, amount}})
  end

  test "amounts add up" do
    for %{"old" => old, "new" => new, "sum" => sum} <- @fixtures["merge"],
        do: assert({old, new, Wx.Amounts.merge(old, new)} == {old, new, sum})
  end
end
