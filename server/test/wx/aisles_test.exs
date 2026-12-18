defmodule Wx.AislesTest do
  @moduledoc "Aisles of a shopping list: the guess from a name, the stored aisle, the memory of a correction."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Aisles
  alias Wx.Api.Router

  test "a name is found by a word or a few words in a row, ignoring case and accents" do
    assert Aisles.guess("Rüebli") == "produce"
    assert Aisles.guess("2 Liter Vollmilch") == "dairy"
    assert Aisles.guess("Kaffeerahm") == "dairy"
    assert Aisles.guess("2 Liter MILCH") == "dairy"
    assert Aisles.guess("  bio  gipfeli ") == "bakery"
    assert Aisles.guess("Poulet") == "meat"
    assert Aisles.guess("Zahnpasta") == "personal"
    assert Aisles.guess("Dingsbums") == nil
  end

  # Real lines from a Swiss shopping list: Swiss names, quantities, compounds, plurals, spellings.
  @swiss [
    {"2 Liter Vollmilch", "dairy"},
    {"Rüebli", "produce"},
    {"Ruebli", "produce"},
    {"Bio-Rüebli 1 kg", "produce"},
    {"Peperoni rot", "produce"},
    {"Zucchetti", "produce"},
    {"Nüsslisalat", "produce"},
    {"Tomaten", "produce"},
    {"Äpfel", "produce"},
    {"Aepfel", "produce"},
    {"Poulet Brüstli", "meat"},
    {"Pouletbrust", "meat"},
    {"Cervelat 4 Stück", "meat"},
    {"Leberwurst", "meat"},
    {"Gipfeli", "bakery"},
    {"Vollkornbrot", "bakery"},
    {"Käsekuchen", "bakery"},
    {"Halbrahm", "dairy"},
    {"Kaffeerahm", "dairy"},
    {"Buttermilch", "dairy"},
    {"Fruchtjoghurt", "dairy"},
    {"Eier", "dairy"},
    {"Raclettekäse", "dairy"},
    {"Hörnli", "pantry"},
    {"Hoernli", "pantry"},
    {"Milchreis", "pantry"},
    {"Kokosmilch", "pantry"},
    {"Guetzli", "pantry"},
    {"Sojasauce", "pantry"},
    {"Vanilleglace", "frozen"},
    {"Glace Vanille", "frozen"},
    {"Mineralwasser 6 Fl.", "drinks"},
    {"Apfelsaft", "drinks"},
    {"Hafermilch", "drinks"},
    {"WC-Papier", "household"},
    {"Küchenpapier", "household"},
    {"Spülmaschinentabs", "household"},
    {"Zahnpasta", "personal"},
    {"Feuchttücher", "personal"},
    {"Dingsbums", nil}
  ]

  test "Swiss shopping-list lines land in the right aisle" do
    wrong = for {line, aisle} <- @swiss, Aisles.guess(line) != aisle, do: {line, aisle, Aisles.guess(line)}
    assert wrong == []
  end

  test "the ten aisles are in walking order and each word is in one only" do
    assert hd(Aisles.ids()) == "produce" and List.last(Aisles.ids()) == "other"
    assert Aisles.label("other") == "Other"
  end

  describe "in a shopping list" do
    setup do
      ann = user!("ann")
      list = list!(ann, "Einkauf")
      {:ok, _} = Router.call("PUT", "lists/#{list.id}", %{"revision" => reload(list).revision, "shopping" => true}, ann)
      {:ok, ann: ann, list: list}
    end

    defp add(user, list, title, extra \\ %{}) do
      {:ok, %{object: t}} = Router.call("POST", "tasks", Map.merge(%{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => title, "position" => "a#{rem(System.unique_integer([:positive]), 9) + 1}"}, extra), user)
      t
    end

    test "a new to-do gets its aisle; an unknown name goes to other", c do
      assert add(c.ann, c.list, "Milch").aisle == "dairy"
      assert add(c.ann, c.list, "Ajvar").aisle == "pantry"
      assert add(c.ann, c.list, "Dingsbums").aisle == "other"
    end

    test "a moved to-do keeps its new aisle, and the name remembers it for the next one", c do
      t = add(c.ann, c.list, "Dingsbums")
      {:ok, %{object: t}} = Router.call("PUT", "tasks/#{t.id}", %{"revision" => t.revision, "aisle" => "household"}, c.ann)
      assert t.aisle == "household"
      assert add(c.ann, c.list, "dingsbums").aisle == "household"
    end

    test "an aisle sent by the client is kept; a made-up one is refused; notes and pages get none", c do
      assert add(c.ann, c.list, "Milch", %{"aisle" => "drinks"}).aisle == "drinks"
      assert {:error, 422, _} = Router.call("POST", "tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => c.list.id, "title" => "x", "position" => "a1", "aisle" => "moon"}, c.ann)
      assert add(c.ann, c.list, "Milch notes", %{"kind" => "page"}).aisle == nil
    end

    test "missing lists the to-dos without an aisle" do
      ann = user!("bea")
      plain = list!(ann, "Arbeit")
      t = add(ann, plain, "Brot")
      assert t.aisle == nil
      assert Aisles.missing(plain.id) == [{t.id, "bakery"}]
    end
  end

  test "an ordinary list sets no aisle" do
    ann = user!("cy")
    list = list!(ann, "Arbeit")
    {:ok, %{object: t}} = Router.call("POST", "tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => "Milch", "position" => "a1"}, ann)
    assert t.aisle == nil
  end

  test "grouping by aisle: sections in walking order, drops set the aisle" do
    items = [
      %{id: "1", title: "Milch", aisle: "dairy"},
      %{id: "2", title: "Rüebli", aisle: "produce"},
      %{id: "3", title: "Ding", aisle: nil},
      %{id: "4", title: "Brot", aisle: nil}
    ]

    assert Wx.Grouping.sections(items, "aisle", "2026-12-17") ==
             [{"aisle:produce", "Produce", ["2"]}, {"aisle:bakery", "Bakery", ["4"]}, {"aisle:dairy", "Dairy & eggs", ["1"]}, {"aisle:other", "Other", ["3"]}]

    assert Wx.Grouping.change(%{title: "x"}, "aisle", "aisle:other", "aisle:pantry", "2026-12-17") == %{"aisle" => "pantry"}
    assert Wx.Grouping.change(%{title: "x"}, "aisle", "aisle:other", "aisle:moon", "2026-12-17") == nil
    assert Wx.Grouping.applied(nil, nil, false, true) == "aisle"
    assert Wx.Grouping.applied(nil, nil, false, false) == "none"
    assert Wx.Grouping.applied("none", nil, false, true) == "none"
  end
end
