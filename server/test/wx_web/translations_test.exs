defmodule WxWeb.TranslationsTest do
  use ExUnit.Case, async: true

  # After changing a text in the code: `mix gettext.extract --merge`, then add the German one.
  @pot "priv/gettext/default.pot"
  @de "priv/gettext/de/LC_MESSAGES/default.po"

  defp messages(path), do: path |> Expo.PO.parse_file!() |> Map.fetch!(:messages)
  defp text(parts), do: IO.iodata_to_binary(parts)
  defp placeholders(string), do: ~r/%\{(\w+)\}/ |> Regex.scan(string, capture: :all_but_first) |> List.flatten() |> Enum.sort()

  test "every text has a German one, with the same placeholders" do
    german = messages(@de)
    assert length(german) == length(messages(@pot))

    for message <- german do
      {id, ids, strings} =
        case message do
          %Expo.Message.Singular{} = m -> {text(m.msgid), [text(m.msgid)], [text(m.msgstr)]}
          %Expo.Message.Plural{} = m -> {text(m.msgid), [text(m.msgid), text(m.msgid_plural)], m.msgstr |> Enum.sort() |> Enum.map(fn {_, s} -> text(s) end)}
        end

      assert Enum.all?(strings, &(&1 != "")), "no German text for #{inspect(id)}"

      for string <- strings, do: assert(placeholders(string) -- placeholders(Enum.max_by(ids, &length(placeholders(&1)))) == [], "placeholders differ in #{inspect(id)}")
    end
  end

  test "the fixture texts the web shows are the files'" do
    texts = Wx.SignInText.all()
    for text <- WxWeb.FixtureTexts.sign_in(), do: assert(text in texts, "#{inspect(text)} isn't in fixtures/sign_in_text.json")
    assert Enum.sort(WxWeb.FixtureTexts.empty_states()) == Enum.sort(Wx.EmptyState.all())

    labels = "../fixtures/settings.json" |> File.read!() |> Jason.decode!() |> Map.fetch!("labels") |> Map.values() |> Enum.flat_map(fn choices -> Enum.map(choices, &hd/1) end)
    assert Enum.sort(WxWeb.FixtureTexts.setting_choices()) == Enum.sort(Enum.uniq(labels))
  end

  test "German is chosen from the browser's languages, or the setting" do
    assert WxWeb.Locale.from_header("de-CH,de;q=0.9,en;q=0.8") == "de"
    assert WxWeb.Locale.from_header("fr;q=0.9, en;q=0.8") == "en"
    assert WxWeb.Locale.from_header("en-US,en;q=0.9,de;q=0.8") == "en"
    assert WxWeb.Locale.from_header("fr, de;q=0.5") == "de"
    assert WxWeb.Locale.from_header(nil) == "en"
    assert WxWeb.Locale.resolve_choice("system", "de") == "de"
    assert WxWeb.Locale.resolve_choice("en", "de") == "en"
    assert WxWeb.Locale.resolve_choice("de", nil) == "de"
    assert WxWeb.Locale.resolve_choice("system", nil) == "en"
  end
end
