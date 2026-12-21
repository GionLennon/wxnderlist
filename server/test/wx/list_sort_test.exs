defmodule Wx.ListSortTest do
  @moduledoc "The same cases as WxCore (fixtures/list_sort.json)."
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/list_sort.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "every sort puts the list's to-dos in the fixture's order" do
    tasks =
      for t <- @fixture["tasks"],
          do: %{id: t["id"], title: t["title"], due_date: t["due_date"] && Date.from_iso8601!(t["due_date"])}

    for c <- @fixture["cases"] do
      assert Wx.ListSort.sort(tasks, c["sort"], c["manual_order"]) |> Enum.map(& &1.title) == c["titles"], inspect(c["sort"])
    end
  end

  test "numbers in titles sort by their value (2 before 10)" do
    tasks = for t <- @fixture["numbers"]["tasks"], do: %{id: t["id"], title: t["title"], due_date: nil}
    assert Wx.ListSort.sort(tasks, "alpha", []) |> Enum.map(& &1.title) == @fixture["numbers"]["titles"]
  end
end
