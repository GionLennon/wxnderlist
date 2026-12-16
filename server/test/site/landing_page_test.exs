defmodule Wx.Site.LandingPageTest do
  @moduledoc """
  The landing page (site/public/index.html) is calm: one still, soft glow behind the icon and
  nothing drifting or bobbing forever. The only endless animation is the sign-up's spinner,
  shown while it's sending.
  """
  use ExUnit.Case, async: true

  @page Path.expand("../../../site/public/index.html", __DIR__) |> File.read!()

  test "nothing moves forever but the sending spinner" do
    infinite = Regex.scan(~r/([.\w-]+)\s*\{[^}]*animation:[^;}]*infinite/, @page) |> Enum.map(&Enum.at(&1, 1))
    assert infinite == [".spin"]
    refute @page =~ "@keyframes drift"
    refute @page =~ "@keyframes float"
  end

  test "one still glow, drawn with a gradient, and no blobs" do
    assert @page =~ ~s(<div class="glow" aria-hidden="true"></div>)
    [glow] = Regex.scan(~r/\.glow \{ position[^}]*\}/, @page) |> List.flatten()
    assert glow =~ "radial-gradient(" and not (glow =~ "animation") and not (glow =~ "blur(")
  end
end
