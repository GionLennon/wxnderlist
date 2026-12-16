defmodule Wx.MemberNameTest do
  # fixtures/member-names.json: the same cases WxCore's MemberName passes.
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/member-names.json", __DIR__) |> File.read!() |> Jason.decode!()
  @external_resource Path.expand("../../../fixtures/member-names.json", __DIR__)

  for c <- @fixture["cases"] do
    @c c
    test "member name: #{c["name"]}" do
      %{"input" => i, "expect" => e} = @c
      got = Wx.MemberName.of(i["name"], i["agent"], i["owner_name"])
      assert %{name: e["name"], owner: e["owner"], plain: e["plain"], spoken: e["spoken"]} == got
    end
  end

  test "from the users by id" do
    users = %{
      "n" => %{id: "n", name: "Noel Hart", kind: "person"},
      "c" => %{id: "c", name: "Claude for Wx", kind: "agent", owner_id: "n"},
      "x" => %{id: "x", name: "Orphan", kind: "agent", owner_id: "gone"}
    }

    assert %{owner: "Noel", spoken: "Claude for Wx, Noel's agent"} = Wx.MemberName.for_user(users, "c")
    assert %{owner: nil, spoken: "Orphan, an agent"} = Wx.MemberName.for_user(users, "x")
    assert %{owner: nil, name: "Noel Hart"} = Wx.MemberName.for_user(users, "n")
    assert Wx.MemberName.for_user(users, "nobody") == nil
    assert Wx.MemberName.for_user(users, nil) == nil
  end
end
