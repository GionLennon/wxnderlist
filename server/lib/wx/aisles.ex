defmodule Wx.Aisles do
  @moduledoc """
  The aisles of a shopping list: ten fixed ones in the order you walk through a shop, and the
  aisle a new item belongs in, found from its name by a list of words (Swiss ones included).

  The aisle is stored on the item (`aisle`). It is set once, when the item is made; moving it
  to another aisle sets it again and sticks. What isn't known goes to "other". A name that is
  already in the list (ticked or not) takes the aisle that item has, so a correction is
  remembered for the next time.

  A name matches when a word of it, or two or three words in a row, are on the list (case,
  accents and spaces ignored): "2 Liter Vollmilch" and "Bio Rüebli" are found, "Kaffeerahm"
  as a whole word is not (it isn't on the list).
  """
  import Ecto.Query

  @aisles [
    {"produce", "Obst & Gemüse"},
    {"bakery", "Brot & Backwaren"},
    {"dairy", "Milch & Eier"},
    {"meat", "Fleisch & Fisch"},
    {"frozen", "Tiefkühl"},
    {"pantry", "Vorrat"},
    {"drinks", "Getränke"},
    {"household", "Haushalt"},
    {"personal", "Körperpflege"},
    {"other", "Andere"}
  ]

  @ids Enum.map(@aisles, &elem(&1, 0))

  def ids, do: @ids
  def label(id), do: Enum.find_value(@aisles, "Andere", fn {i, l} -> i == id && l end)
  def rank(id), do: Enum.find_index(@ids, &(&1 == id)) || length(@ids) - 1
  def valid?(id), do: id in @ids

  @words %{
    "produce" => ~w(Apfel Äpfel Birne Birnen Banane Bananen Orange Orangen Zitrone Zitronen Mandarinen Clementinen Trauben Erdbeeren Himbeeren Heidelbeeren Melone Ananas Mango Avocado Kiwi
      Tomate Tomaten Gurke Gurken Salat Nüsslisalat Eisbergsalat Rucola Spinat Rüebli Karotten Kartoffeln Härdöpfel Zwiebeln Zwiebel Knoblauch Lauch Peperoni Paprika Zucchetti Zucchini
      Aubergine Broccoli Brokkoli Blumenkohl Kohlrabi Fenchel Sellerie Radieschen Champignons Pilze Ingwer Petersilie Basilikum Schnittlauch Kürbis Randen Spargeln Spargel Bohnen Erbsen Mais),
    "bakery" => ~w(Brot Zopf Gipfeli Brötli Brötchen Semmeln Weggli Toast Toastbrot Baguette Ruchbrot Vollkornbrot Croissant Brezel Berliner Cakes Kuchen Torte Knäckebrot Wähe),
    "dairy" => ~w(Milch Vollmilch Rahm Halbrahm Schlagrahm Sahne Butter Joghurt Quark Hüttenkäse Käse Mozzarella Parmesan Gruyère Emmentaler Raclette Feta Eier Ei Schmand Crème-fraîche Margarine Ricotta Mascarpone),
    "meat" => ~w(Fleisch Poulet Hähnchen Huhn Pouletbrust Schweinefleisch Rindfleisch Hackfleisch Hacktätschli Schinken Speck Wurst Cervelat Bratwurst Salami Lachs Thon Fisch Forelle Crevetten Garnelen Steak Geschnetzeltes Rindsfilet),
    "frozen" => ~w(Tiefkühlpizza Glace Eis Pommes Fischstäbchen Tiefkühlgemüse Tiefkühlbeeren Rahmspinat Eiswürfel),
    "pantry" => ~w(Mehl Zucker Salz Pfeffer Reis Teigwaren Pasta Spaghetti Hörnli Penne Nudeln Couscous Haferflocken Müesli Cornflakes Konfitüre Honig Nutella Öl Olivenöl Essig Senf Ketchup Mayonnaise
      Mayo Sauce Passata Dosentomaten Linsen Kichererbsen Nüsse Mandeln Guetzli Schokolade Chips Zopfmehl Hefe Backpulver Bouillon Gewürze Ajvar Kaffee Tee Konserven Thunfisch),
    "drinks" => ~w(Wasser Mineralwasser Sirup Süssgetränk Süssgetränke Cola Fanta Eistee Orangensaft Apfelsaft Saft Bier Wein Prosecco Sprudel Hafermilch Sojamilch Mandelmilch),
    "household" => ~w(Toilettenpapier Haushaltspapier Küchenpapier Servietten Spülmittel Waschmittel Weichspüler Putzmittel Abfallsäcke Kehrichtsäcke Müllsäcke Schwamm Alufolie Backpapier Gefrierbeutel Batterien Glühbirne Kerzen Reiniger Spülmaschinentabs Tabs),
    "personal" => ~w(Zahnpasta Zahnbürste Shampoo Duschgel Seife Deo Deodorant Rasierschaum Rasierer Tampons Binden Wattestäbchen Taschentücher Sonnencreme Handcreme Bodylotion Haargel Zahnseide Pflaster Mundwasser)
  }

  @index (for {aisle, words} <- @words, word <- words, into: %{} do
            {Wx.Reuse.key(word), aisle}
          end)

  @doc "The aisle a name suggests, or nil."
  def guess(title) when is_binary(title) do
    words = title |> Wx.Reuse.key() |> String.split(~r/[^\p{L}\p{N}-]+/u, trim: true)

    Enum.find_value(3..1//-1, fn n ->
      words |> Enum.chunk_every(n, 1, :discard) |> Enum.find_value(&Map.get(@index, Enum.join(&1, " ")))
    end)
  end

  def guess(_), do: nil

  @doc "The aisle for a new to-do in `list_id`: what an item of that name there has, else the guess, else other."
  def for_new(list_id, title) do
    from_list =
      case Wx.Reuse.find(list_id, title) do
        %{aisle: aisle} when is_binary(aisle) -> aisle
        _ -> nil
      end

    from_list || guess(title) || "other"
  end

  @doc "`{id, aisle}` for the to-dos of a list that have none (when it becomes a shopping list)."
  def missing(list_id) do
    for t <- Wx.Repo.all(from t in Wx.Task, where: t.list_id == ^list_id and t.kind == "todo" and is_nil(t.aisle) and is_nil(t.deleted_at)),
        do: {t.id, guess(t.title) || "other"}
  end
end
