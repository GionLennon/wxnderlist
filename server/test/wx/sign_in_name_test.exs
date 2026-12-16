defmodule Wx.SignInNameTest do
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/sign_in_name.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "guesses only plausible names (fixtures/sign_in_name.json, as WxCore)" do
    assert length(@fixture["cases"]) > 20

    for %{"input" => input, "expect" => expect} <- @fixture["cases"] do
      assert Wx.SignInName.guess(input) == expect, inspect(input)
    end
  end

  test "a new account is named with the guess, else the address's part before the @" do
    assert Wx.SignIn.guess_name("ann.smith@example.com") == "Ann Smith"
    assert Wx.SignIn.guess_name("ann.iphone.1797185586@example.com") == "Ann.iphone.1797185586"
  end
end
