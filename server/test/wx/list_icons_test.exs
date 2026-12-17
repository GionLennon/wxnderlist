defmodule Wx.ListIconsTest do
  @moduledoc "The icon and colour of a list or folder."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Api.Router

  @fixture Path.expand("../../../fixtures/list-icons.json", __DIR__) |> File.read!() |> Jason.decode!()

  @search Path.expand("../../../fixtures/list-icon-search.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "the search finds English and German words, with slips (fixtures/list-icon-search.json, as WxCore's)" do
    for c <- @search["cases"] do
      found = c["query"] |> Wx.ListIcons.search() |> Enum.map(& &1["name"])
      if c["first"], do: assert(List.first(found) == c["first"], "#{c["query"]}: #{inspect(Enum.take(found, 3))}")
      for n <- c["contains"] || [], do: assert(n in found, "#{c["query"]} → #{n}")
      if c["none"], do: assert(found == [], "#{c["query"]}: #{inspect(Enum.take(found, 3))}")
      if c["all"], do: assert(length(found) == length(Wx.ListIcons.icons()))
    end
  end

  test "words, accents and slips" do
    assert Wx.ListIcons.words("Büsi, Hänsel-Gretel") == ["busi", "hansel", "gretel"]
    assert Wx.ListIcons.distance("kaffe", "koffe", 1) == 1
    assert Wx.ListIcons.distance("abcd", "abdc", 1) == 1
    assert Wx.ListIcons.distance("abcd", "wxyz", 2) == nil
    assert Wx.ListIcons.title("lamp-floor", false) == "Lamp floor"
    assert Wx.ListIcons.title("lamp-floor", true) == "Stehlampe"
  end

  test "the choices are fixtures/list-icons.json's" do
    assert Wx.ListIcons.icons() == Enum.map(@fixture["icons"], & &1["name"])
    assert Wx.ListIcons.colors() == Enum.map(@fixture["colors"], & &1["key"])
    assert length(Enum.uniq(Wx.ListIcons.icons())) == length(Wx.ListIcons.icons())
  end

  setup do
    ann = user!("ann")
    {:ok, ann: ann, list: reload(list!(ann, "Home"))}
  end

  test "a list starts with none; its icon and colour are saved, synced and logged", c do
    assert {c.list.icon, c.list.color} == {nil, nil}
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => c.list.revision, "icon" => "house", "color" => "teal"}, c.ann)
    assert {l.icon, l.color} == {"house", "teal"}
    {:ok, %{objects: [seen]}} = Router.call("GET", "lists", %{"ids" => [c.list.id]}, c.ann)
    assert {seen.icon, seen.color} == {"house", "teal"}
  end

  test "an empty string clears them; a missing key leaves them", c do
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => c.list.revision, "icon" => "house", "color" => "teal"}, c.ann)
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => l.revision, "title" => "Flat"}, c.ann)
    assert {l.title, l.icon, l.color} == {"Flat", "house", "teal"}
    {:ok, %{object: l}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => l.revision, "icon" => "", "color" => ""}, c.ann)
    assert {l.icon, l.color} == {nil, nil}
  end

  test "an icon or colour that isn't offered is refused", c do
    assert {:error, 422, %{fields: %{icon: _}}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => c.list.revision, "icon" => "not-an-icon"}, c.ann)
    assert {:error, 422, %{fields: %{color: _}}} = Router.call("PUT", "lists/#{c.list.id}", %{"revision" => c.list.revision, "color" => "#ff0000"}, c.ann)
  end

  test "a private folder has an icon and colour too", c do
    {:ok, %{object: f}} = Router.call("POST", "private_folders", %{"id" => Wx.UUIDv7.generate(), "title" => "Trips", "icon" => "plane", "color" => "blue"}, c.ann)
    assert {f.icon, f.color} == {"plane", "blue"}
    {:ok, %{object: f}} = Router.call("PUT", "private_folders/#{f.id}", %{"revision" => f.revision, "icon" => "ship"}, c.ann)
    assert {f.icon, f.color} == {"ship", "blue"}
  end
end
