defmodule Wx.ThemeTest do
  @moduledoc "The web's built-in themes are the theme builder's (fixtures/color-system.json), like WxCore's."
  use Wx.DataCase, async: true

  alias Wx.ColorSystem, as: CS

  @fixture Path.expand("../../../fixtures/color-system.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "the builder's eight themes, in its order, with exactly its sets" do
    assert Wx.Theme.names() == ["Classic", "Notes", "Catppuccin", "Rosé Pine", "Ayu", "Everforest", "Mint", "Purple"]

    for t <- @fixture["themes"] do
      theme = Wx.Theme.get(t["name"])
      assert theme.id == t["id"]
      assert theme.light == CS.set(false, t["light"]["set"]), t["id"]
      assert theme.dark == CS.set(true, t["dark"]["set"]), t["id"]
    end
  end

  test "Classic is the default; the older themes show as their successors" do
    assert Wx.Theme.default_name() == "Classic"
    assert Wx.Theme.get("nope").name == "Classic"
    assert Wx.Theme.get("Nord").name == "Classic"
    assert Wx.Theme.get("Catppuccin Macchiato").name == "Catppuccin"
    assert Wx.Theme.get("Rosé Pine Dawn").name == "Rosé Pine"
    assert Wx.Theme.get("Ayu Mirage").name == "Ayu"
    assert Wx.Theme.get("Everforest Dark").name == "Everforest"
    assert Wx.Theme.get("Dark Notes").name == "Notes"
    for {_, new} <- Wx.Theme.former_names(), do: assert(new in Wx.Theme.names())
  end

  test "an older dark theme stays dark until an appearance is chosen" do
    assert Wx.Theme.default_appearance("Everforest Dark") == "dark"
    assert Wx.Theme.default_appearance("Nord") == "dark"
    assert Wx.Theme.default_appearance("Everforest Light") == "system"
    assert Wx.Theme.default_appearance("Rosé Pine") == "system"
    assert Wx.Theme.default_appearance("Classic") == "system"
  end

  test "each theme's font, sound and widget look, as WxCore has them" do
    assert {Wx.Theme.get("Classic").font, Wx.Theme.get("Classic").sound, Wx.Theme.get("Classic").widget} == {"rounded", "pop", "soft"}
    assert {Wx.Theme.get("Notes").font, Wx.Theme.get("Notes").sound, Wx.Theme.get("Notes").widget} == {"grotesk", "pencil", "outline"}
    assert Wx.Theme.get("Rosé Pine").font == "serif"
  end

  test "one set's declarations: every colour variable and derived colour, the font, the colour scheme" do
    css = Wx.Theme.css("Everforest", "theme", "dark")
    resolved = CS.resolve(Wx.Theme.get("Everforest").dark)
    assert css =~ "--bg-raised: #{resolved["bg.raised"]};" and css =~ "--nav-selected: #{resolved["navSelected"]};"
    assert css =~ "--fg-danger: " and css =~ "--detail-actions: " and css =~ "--on-btn-on: " and css =~ "--pills-tint: "
    refute css =~ "--row-sel" or css =~ "--text2" or css =~ "--button-style"
    assert css =~ "--font: 'New York'" and css =~ "color-scheme: dark"
    assert Wx.Theme.css("Classic", "mono") =~ "--font: ui-monospace"
    assert Wx.Theme.css("Classic") =~ "color-scheme: light"
  end

  test "the page follows the device unless light or dark is chosen" do
    light = CS.resolve(Wx.Theme.get("Classic").light)["bg.base"]
    dark = CS.resolve(Wx.Theme.get("Classic").dark)["bg.base"]
    system = Wx.Theme.stylesheet("#wx-app", "Classic")
    assert system =~ ~r/^#wx-app \{ [^}]*--bg-base: #{light};/
    assert system =~ ~r/@media \(prefers-color-scheme: dark\) \{ #wx-app \{ [^}]*--bg-base: #{dark};/
    assert Wx.Theme.stylesheet("#wx-app", "Classic", "theme", "dark") =~ "--bg-base: #{dark};"
    refute Wx.Theme.stylesheet("#wx-app", "Classic", "theme", "dark") =~ "prefers-color-scheme"
    refute Wx.Theme.stylesheet("#wx-app", "Classic", "theme", "light") =~ dark
  end

  test "the checkbox's X is drawn in the set's on.solid colour" do
    on_solid = CS.resolve(Wx.Theme.get("Classic").light)["on.solid"] |> String.replace("#", "%23")
    assert Wx.Theme.css("Classic") =~ ~s[--tick: url("data:image/svg+xml,]
    assert Wx.Theme.css("Classic") =~ "fill='#{on_solid}'"
  end

  describe "settings" do
    import Wx.SyncHelpers

    test "the themes (and the older names, from older apps), the appearances and the fonts are accepted; anything else isn't" do
      # A setting is one row per person and key, so each value is tried on someone new.
      post = fn key, value ->
        Wx.Api.Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => key, "value" => value}, user!("ann"))
      end

      assert {:ok, _} = post.("theme", "Rosé Pine")
      assert {:ok, _} = post.("theme", "Nord")
      assert {:ok, _} = post.("appearance", "dark")
      assert {:ok, _} = post.("font", "serif")
      assert {:error, _, _} = post.("theme", "Hot Pink")
      assert {:error, _, _} = post.("appearance", "sepia")
    end
  end
end
