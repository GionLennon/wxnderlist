defmodule Wx.PagePreviewTest do
  @moduledoc "A page item's mark showing what's on its page: the same bars as WxCore's PagePreview (fixtures/page_preview.json)."
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/page_preview.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "the fixture cases draw their bars" do
    for c <- @fixture["cases"] do
      expected = Enum.map(c["lines"], &%{bars: Enum.map(&1["bars"], fn [x, w] -> {x, w} end), dim: &1["dim"] || false})
      assert Wx.PagePreview.lines(c["text"], c["title"]) == expected, c["name"]
    end
  end

  test "no page has the title's bar alone" do
    assert Wx.PagePreview.lines(nil, "Anything") == [%{bars: [{0, 4}], dim: false} | List.duplicate(%{bars: [], dim: false}, 3)]
  end
end
