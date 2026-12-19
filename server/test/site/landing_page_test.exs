defmodule Wx.Site.LandingPageTest do
  @moduledoc """
  The landing page (site/public/index.html) is calm: nothing on it drifts or bobs forever.
  """
  use ExUnit.Case, async: true

  @page Path.expand("../../../site/public/index.html", __DIR__) |> File.read!()

  test "nothing moves forever" do
    infinite = Regex.scan(~r/([.\w-]+)\s*\{[^}]*animation:[^;}]*infinite/, @page) |> Enum.map(&Enum.at(&1, 1))
    assert infinite == []
    refute @page =~ "@keyframes drift"
    refute @page =~ "@keyframes float"
  end
end
