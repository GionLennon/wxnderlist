defmodule Wx.StarPlacementTest do
  @moduledoc "Starring and unstarring move a to-do as fixtures/star_position.json says (shared with WxCore)."
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/star_position.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "every case in the shared fixture" do
    for c <- @fixture["cases"] do
      {items, _} =
        Enum.map_reduce(c["tasks"], nil, fn [id, starred], last ->
          p = Wx.FractionalIndex.key_between!(last, nil)
          {%{id: id, position: p, starred: starred}, p}
        end)

      [id, starred] = c["change"]
      moved = Wx.StarPlacement.position(id, starred, items)
      order = items |> Enum.map(&if(&1.id == id, do: %{&1 | position: moved || &1.position}, else: &1)) |> Enum.sort_by(&{&1.position, &1.id}) |> Enum.map(& &1.id)
      assert order == c["order"], "#{c["name"]}: #{inspect(order)}"
    end
  end

  test "every new_at_top case in the shared fixture" do
    for c <- @fixture["new_at_top"] do
      {items, _} =
        Enum.map_reduce(c["tasks"], nil, fn [id, starred], last ->
          p = Wx.FractionalIndex.key_between!(last, nil)
          {%{id: id, position: p, starred: starred}, p}
        end)

      first = Enum.at(items, 0)[:position]
      new = Wx.StarPlacement.new_at_top(c["starred"], items, first)
      order = [%{id: "new", position: new} | items] |> Enum.sort_by(&{&1.position, &1.id}) |> Enum.map(& &1.id)
      assert order == c["order"], "#{c["name"]}: #{inspect(order)}"
    end
  end
end
