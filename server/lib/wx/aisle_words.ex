defmodule Wx.AisleWords do
  @moduledoc """
  The words behind Wx.Aisles: whole names (Swiss and German, an underscore is a space) and the
  heads of compounds (a word that ends in one of them, "Kaffeerahm" in "rahm", "Vollkornbrot" in
  "brot"). A whole name beats a head, so "Milchreis" (pantry) isn't taken for milk.
  """

  @names %{
    "produce" => ~w(Apfel Äpfel Birne Birnen Banane Bananen Orange Orangen Zitrone Zitronen Limette Limetten Mandarine Mandarinen Clementinen Grapefruit Pomelo Trauben Erdbeeren Himbeeren Heidelbeeren Brombeeren
      Kirschen Zwetschgen Pflaumen Aprikosen Pfirsich Pfirsiche Nektarinen Melone Wassermelone Ananas Mango Avocado Kiwi Feigen Datteln Granatapfel Rhabarber Früchte Obst Gemüse
      Tomate Tomaten Cherrytomaten Cherrytömmli Tomätli Gurke Gurken Salat Nüsslisalat Nüssler Feldsalat Eisbergsalat Kopfsalat Lattich Rucola Spinat Mangold Krautstiel Chicorée Endivien Cicorino Fenchel
      Rüebli Karotte Karotten Kartoffel Kartoffeln Härdöpfel Härdöpfeln Süsskartoffeln Zwiebel Zwiebeln Schalotten Knoblauch Lauch Peperoni Paprika Chili Zucchetti Zucchini Aubergine Auberginen Broccoli Brokkoli
      Blumenkohl Karfiol Rosenkohl Rotkohl Weisskohl Wirz Chinakohl Kabis Kohlrabi Sellerie Radieschen Rettich Randen Rande Rote_Bete Pastinaken Champignons Pilze Pfifferlinge Eierschwämme Steinpilze
      Ingwer Peterli Petersilie Basilikum Schnittlauch Koriander Dill Minze Rosmarin Thymian Salbei Kräuter Kürbis Spargel Spargeln Bohnen Erbsen Zuckerschoten Mais Maiskolben Oliven Sprossen Frühlingszwiebeln),
    "bakery" => ~w(Brot Zopf Butterzopf Gipfeli Brötli Brötchen Semmel Semmeln Weggli Weggen Toast Toastbrot Baguette Ruchbrot Halbweissbrot Vollkornbrot Bürli Brezel Brezeln Croissant Croissants Berliner Nussgipfel
      Schoggigipfel Kuchen Torte Cake Cakes Muffins Wähe Fladenbrot Pita Tortillas Wraps Knäckebrot Zwieback Paniermehl Laugenbrezel Laugenstange Laugengebäck Grittibänz Mailänderli Brownies Teigwaren_frisch Pizzateig Blätterteig Kuchenteig Mürbeteig),
    "dairy" => ~w(Milch Vollmilch Halbfettmilch Magermilch Rahm Halbrahm Vollrahm Schlagrahm Schlagsahne Sahne Kaffeerahm Butter Joghurt Jogurt Quark Hüttenkäse Frischkäse Philadelphia Käse Mozzarella Parmesan Gruyère
      Greyerzer Emmentaler Appenzeller Raclette Raclettekäse Fondue Tilsiter Tête_de_Moine Camembert Brie Gorgonzola Feta Halloumi Ziger Schabziger Eier Eier_frisch Ei Schmand Saurer_Halbrahm Crème_fraîche Margarine Ricotta Mascarpone Skyr
      Buttermilch Kefir Vanillesauce Griessbrei Pudding Reibkäse Käsescheiben),
    "meat" => ~w(Fleisch Poulet Pouletbrust Pouletschenkel Pouletflügeli Pouletgeschnetzeltes Pouletbrüstli Hähnchen Huhn Truthahn Pute Schweinefleisch Schnitzel Plätzli Rindfleisch Rind Kalbfleisch Kalb Lamm Hackfleisch Gehacktes Hackbällchen
      Hacktätschli Burger Cordon_bleu Schinken Rohschinken Kochschinken Speck Bacon Speckwürfeli Wurst Würste Bratwurst Cervelat Servelat Wienerli Frankfurter Salami Landjäger Bündnerfleisch Mortadella Fleischkäse Lyoner Aufschnitt
      Lachs Räucherlachs Thon_frisch Fisch Fischfilet Forelle Egli Eglifilet Felchen Zander Kabeljau Crevetten Garnelen Shrimps Meeresfrüchte Muscheln Tintenfisch Steak Entrecôte Rindsfilet Geschnetzeltes Ragout Siedfleisch Rippli Leber Gnagi Rauchfleisch),
    "frozen" => ~w(Tiefkühlpizza Tiefkühlgemüse Tiefkühlbeeren Tiefkühlfisch Tiefkühlspinat Glace Eis Eiscreme Eiswürfel Pommes Pommes_frites Fischstäbchen Rahmspinat Pizza Gefrorenes Tiefgekühltes Pouletnuggets Nuggets Rösti_tiefgekühlt Eisbecher),
    "pantry" => ~w(Mehl Weissmehl Ruchmehl Zopfmehl Maisstärke Zucker Puderzucker Rohzucker Vanillezucker Salz Pfeffer Gewürz Gewürze Paprikapulver Curry Zimt Muskat Reis Risottoreis Basmatireis Teigwaren Pasta Spaghetti Hörnli Penne Fusilli Nudeln
      Spätzli Couscous Polenta Griess Quinoa Bulgur Haferflocken Müesli Cornflakes Cerealien Konfitüre Marmelade Honig Nutella Nussnougatcreme Erdnussbutter Öl Olivenöl Rapsöl Sonnenblumenöl Sesamöl Kokosöl Essig Balsamico Senf Ketchup Mayonnaise Mayo Sauce Sossen
      Sojasauce Tomatensauce Passata Dosentomaten Pelati Tomatenpüree Tomatenmark Linsen Kichererbsen Kidneybohnen Mais_Dose Dosenmais Nüsse Mandeln Baumnüsse Haselnüsse Erdnüsse Cashew Pistazien Sonnenblumenkerne Chiasamen Leinsamen Rosinen Trockenfrüchte
      Guetzli Biscuits Schokolade Schoggi Schoggipulver Kakao Ovomaltine Chips Nachos Salzstängeli Cracker Hefe Backpulver Natron Bouillon Fond Gemüsebouillon Suppe Fertigsuppe Konserven Thunfisch Sardinen Ravioli Rösti Gnocchi Fertigsauce Kokosmilch Milchreis Kaffee Kaffeebohnen Kaffeekapseln Espresso Nespresso Tee Tees Teebeutel Zwieback_Dose Gelatine Konfi Sirup_Dose Ajvar Hummus Tahini Pesto Tofu Tempeh Falafel Süssstoff Dessert),
    "drinks" => ~w(Wasser Mineralwasser Sprudel Sirup Süssgetränk Süssgetränke Süssgetränk Cola Coca_Cola Fanta Sprite Rivella Eistee Orangensaft Apfelsaft Traubensaft Multivitaminsaft Saft Säfte Most Bier Bierli Wein Rotwein Weisswein Rosé Prosecco Champagner Sekt
      Schnaps Whisky Gin Wodka Rum Likör Aperol Hafermilch Haferdrink Sojamilch Sojadrink Mandelmilch Reisdrink Energydrink Red_Bull Tonic Ginger_Ale Mate Limonade Schorle Süssmost),
    "household" => ~w(Toilettenpapier Papier WC-Papier Haushaltspapier Küchenpapier Küchenrolle Servietten Papiertaschentücher Spülmittel Abwaschmittel Waschmittel Weichspüler Putzmittel Reiniger Allzweckreiniger WC-Reiniger Entkalker Spülmaschinentabs Geschirrspülsalz Glasreiniger
      Abfallsäcke Kehrichtsäcke Müllsäcke Müllbeutel Schwamm Schwämme Putztücher Abwaschlappen Alufolie Backpapier Frischhaltefolie Gefrierbeutel Zewa Batterien Glühbirne Glühbirnen Kerzen Streichhölzer Feuerzeug Tierfutter Katzenfutter Hundefutter Katzenstreu Blumenerde Briefmarken),
    "personal" => ~w(Zahnpasta Zahnbürste Zahnseide Mundwasser Shampoo Spülung Duschgel Seife Flüssigseife Deo Deodorant Rasierschaum Rasierer Rasierklingen Tampons Binden Slipeinlagen Wattestäbchen Wattepads Taschentücher Sonnencreme Handcreme Gesichtscreme Bodylotion
      Haargel Haarspray Haarfarbe Zahnstocher Pflaster Verbandmaterial Kondome Parfum Nagellack Abschminkmittel Lippenbalsam Feuchttücher Windeln Babypflege Kopfschmerztabletten)
  }

  # A word that ends in one of these belongs in that aisle: "Pouletbrustwurst" → wurst. Four letters or more.
  @heads %{
    "produce" => ~w(salat gemüse beeren früchte kraut pilze bohnen),
    "bakery" => ~w(brot brötchen gipfel zopf kuchen torte gebäck),
    "dairy" => ~w(milch rahm sahne joghurt jogurt quark käse),
    "meat" => ~w(fleisch wurst schinken filet steak braten speck brust schenkel),
    "frozen" => ~w(glace),
    "pantry" => ~w(sauce sosse mehl nudeln teigwaren pasta reis öl essig konfitüre marmelade schokolade),
    "drinks" => ~w(wasser saft bier wein sirup),
    "household" => ~w(papier reiniger mittel tabs beutel säcke),
    "personal" => ~w(creme tücher bürste pasta shampoo)
  }

  # Both spellings of a word are looked up: accents dropped ("Rüebli" → "rubli") and the umlaut
  # spelled out ("Rüebli" → "ruebli", as typed on a keyboard without them).
  def forms(word), do: Enum.uniq([Wx.Reuse.key(word), word |> spelled() |> Wx.Reuse.key()])

  def spelled(text), do: text |> String.replace(["ä", "Ä"], "ae") |> String.replace(["ö", "Ö"], "oe") |> String.replace(["ü", "Ü"], "ue")

  def names, do: @names
  def heads, do: @heads
end
