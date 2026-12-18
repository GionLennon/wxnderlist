defmodule Wx.PagePreviewTest do
  @moduledoc "How much is on a page, as its item's mark shows it: the same as WxCore's PagePreview (fixtures/page_preview.json)."
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/page_preview.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "the fixture cases fill their lines" do
    for c <- @fixture["cases"] do
      assert Wx.PagePreview.length(c["text"], c["title"]) == c["length"], c["name"]
      assert Wx.PagePreview.lines(c["text"], c["title"]) == Enum.map(c["lines"], &(&1 && List.to_tuple(&1))), c["name"]
    end
  end

  test "no page has the title's line alone" do
    assert Wx.PagePreview.lines(nil, "Anything") == [{0, 18}, nil, nil, nil]
  end
end
