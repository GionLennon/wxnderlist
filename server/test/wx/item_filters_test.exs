defmodule Wx.ItemFiltersTest do
  @moduledoc """
  The filter pills above a list: tags when its items have them, the kinds otherwise, and a
  menu on All to switch when there are both. The same cases as WxCore (fixtures/item_filters.json).
  """
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/item_filters.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "every case in the shared fixture" do
    for c <- @fixture["cases"] do
      items = c["items"] |> Enum.with_index() |> Enum.map(fn {i, n} -> Map.merge(i, %{"id" => "t#{n}"}) end)
      open = for i <- items, !i["completed"], do: %{id: i["id"], kind: i["kind"], title: i["title"]}
      types = for i <- items, i["file"], into: %{}, do: {i["id"], i["file"]}
      bar = Wx.Web.item_bar(open, types, c["chosen"])
      assert Enum.map(bar.pills, &Tuple.to_list/1) == c["pills"], c["name"]
      assert bar.selected == c["selected"], c["name"]
      assert bar.switchable == c["switchable"], c["name"]
      assert bar.tags == c["tags"], c["name"]
    end
  end

  test "adding with a tag picked adds the tag (the shared fixture's adding cases)" do
    for c <- @fixture["adding"] do
      assert Wx.Web.adding_with_filter(c["title"], c["chosen"]) == c["adds"], c["name"]
    end
  end

  test "a tag picked shows only its items" do
    items = [%{id: "1", kind: "todo", title: "Milk #shop"}, %{id: "2", kind: "todo", title: "Call Sam"}, %{id: "3", kind: "page", title: "List #Shop"}]
    assert Enum.filter(items, &Wx.Web.item_matches?(&1, "tag:shop", %{})) |> Enum.map(& &1.id) == ["1", "3"]
    assert Enum.count(items, &Wx.Web.item_matches?(&1, "types", %{})) == 3
  end

  test "lists and smart lists have pills, but Agents and Completed (as WxCore's ItemFilter.filters)" do
    assert Wx.Web.item_pills?({:list, "l1"})
    for kind <- ~w(today tomorrow assigned starred all), do: assert(Wx.Web.item_pills?({:smart, kind}), kind)
    for kind <- ~w(agents completed), do: refute(Wx.Web.item_pills?({:smart, kind}), kind)
    refute Wx.Web.item_pills?({:search, "milk"})
  end
end
