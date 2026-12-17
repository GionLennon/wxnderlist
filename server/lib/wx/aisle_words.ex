defmodule Wx.AisleWords do
  @moduledoc """
  The words behind Wx.Aisles: whole names (Swiss and German, and English; an underscore is a space) and the
  heads of compounds (a word that ends in one of them, "Kaffeerahm" in "rahm", "Vollkornbrot" in
  "brot"). A whole name beats a head, so "Milchreis" (pantry) isn't taken for milk.
  """

  @german %{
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

  # English names, singular (an ending like "s" or "es" is tried too). A word the German list has too stays where it is.
  @english %{
    "produce" => ~w(Apple Pear Banana Orange Lemon Lime Mandarin Clementine Grapes Strawberry Strawberries Raspberry Raspberries Blueberry Blueberries Cherry Cherries Plum Apricot Peach Nectarine Melon Watermelon Pineapple Mango Avocado Fig Pomegranate Rhubarb Fruit Vegetables Veg Tomato Cucumber Lettuce Salad Iceberg Romaine Arugula Rocket Spinach Chard Endive Fennel Carrot Potato Potatoes Sweet_potato Onion Shallot Garlic Leek Bell_pepper Capsicum Chilli Chili Zucchini Courgette Eggplant Aubergine Broccoli Cauliflower Cabbage Kale Kohlrabi Celery Radish Beetroot Beet Parsnip Mushroom Mushrooms Ginger Parsley Basil Chives Cilantro Coriander Dill Mint Rosemary Thyme Sage Herbs Pumpkin Squash Asparagus Green_beans Peas Corn Olives Sprouts Spring_onion Scallion),
    "bakery" => ~w(Bread Loaf Roll Rolls Bun Buns Toast Baguette Sourdough Bagel Bagels Croissant Croissants Pretzel Pastry Pastries Donut Doughnut Cake Muffin Pie Tart Flatbread Naan Pita Tortilla Wrap Wraps Crispbread Breadcrumbs Brioche Ciabatta Focaccia),
    "dairy" => ~w(Milk Whole_milk Skim_milk Cream Whipping_cream Sour_cream Butter Yoghurt Yogurt Quark Cottage_cheese Cream_cheese Cheese Cheddar Mozzarella Parmesan Feta Halloumi Gouda Brie Camembert Ricotta Mascarpone Egg Eggs Buttermilk Kefir Custard Pudding Grated_cheese Sliced_cheese),
    "meat" => ~w(Meat Chicken Chicken_breast Chicken_thigh Chicken_wings Turkey Beef Mince Minced_meat Ground_beef Steak Pork Pork_chops Lamb Veal Ham Bacon Sausage Sausages Salami Hot_dog Burger Meatballs Ribs Salmon Smoked_salmon Tuna_fresh Fish Fish_fillet Trout Cod Haddock Shrimp Prawns Seafood Mussels),
    "frozen" => ~w(Frozen_pizza Frozen_vegetables Frozen_fruit Frozen_berries Frozen_fish Frozen_spinach Ice_cream Ice_cubes Fries Chips_frozen Fish_fingers Fish_sticks Popsicle Frozen_meals),
    "pantry" => ~w(Flour Sugar Icing_sugar Brown_sugar Salt Pepper Spice Spices Cinnamon Paprika Oil Olive_oil Vinegar Rice Pasta Noodles Spaghetti Penne Macaroni Lentils Chickpeas Beans Oats Oatmeal Porridge Muesli Granola Cereal Cornflakes Jam Honey Peanut_butter Nutella Chocolate Cocoa Biscuits Cookies Crackers Crisps Nuts Almonds Walnuts Peanuts Raisins Soy_sauce Ketchup Mustard Mayonnaise Mayo Tomato_sauce Passata Canned_tomatoes Tomato_paste Stock Broth Bouillon Yeast Baking_powder Baking_soda Tea Coffee Instant_coffee Pickles Tinned_tuna Canned_tuna Syrup Maple_syrup Tahini Hummus),
    "drinks" => ~w(Water Sparkling_water Mineral_water Juice Orange_juice Apple_juice Lemonade Soda Cola Coke Pepsi Tonic Ginger_ale Iced_tea Energy_drink Beer Wine Red_wine White_wine Prosecco Champagne Cider Spirits Whisky Whiskey Vodka Gin Rum Liqueur Oat_milk Oat_drink Soy_milk Almond_milk Rice_milk Smoothie),
    "household" => ~w(Toilet_paper Toilet_roll Paper_towels Kitchen_roll Kitchen_paper Napkins Tissues Dish_soap Washing_up_liquid Dishwasher_tabs Laundry_detergent Washing_powder Fabric_softener Cleaner Bleach Sponge Sponges Bin_bags Trash_bags Garbage_bags Aluminium_foil Tin_foil Baking_paper Parchment_paper Cling_film Plastic_wrap Freezer_bags Batteries Light_bulb Light_bulbs Candles Matches Lighter Pet_food Cat_food Dog_food Cat_litter Stamps),
    "personal" => ~w(Toothpaste Toothbrush Dental_floss Floss Mouthwash Shampoo Conditioner Shower_gel Body_wash Soap Hand_soap Deodorant Razor Razors Shaving_foam Cotton_pads Cotton_buds Tampons Pads Sanitary_pads Nappies Diapers Baby_wipes Wipes Sunscreen Sun_cream Lotion Moisturiser Moisturizer Hand_cream Face_cream Lip_balm Hairspray Hair_gel Plasters Band_aids Tissue_pocket Perfume Nail_polish Makeup_remover Condoms)
  }

  @names Map.merge(@german, @english, fn _aisle, german, english -> german ++ english end)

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
