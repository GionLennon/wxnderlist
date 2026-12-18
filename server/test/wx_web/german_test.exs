defmodule WxWeb.GermanTest do
  use ExUnit.Case, async: true

  # After a merge of the original: `mix gettext.extract --merge` finds its new texts
  # (the settings templates too: WxWeb.TranslatedTemplates), and this fails until each has its German.
  test "every text in the German catalog has its German, none is only guessed (fuzzy)" do
    po = Expo.PO.parse_file!("priv/gettext/de/LC_MESSAGES/default.po")

    unfinished =
      for %Expo.Message.Singular{msgid: id, msgstr: str, flags: flags} <- po.messages,
          IO.iodata_to_binary(str) == "" or ["fuzzy"] in flags,
          do: IO.iodata_to_binary(id)

    assert unfinished == [], "No German yet:\n" <> Enum.join(unfinished, "\n")
  end

  test "plural texts have every form" do
    po = Expo.PO.parse_file!("priv/gettext/de/LC_MESSAGES/default.po")

    open =
      for %Expo.Message.Plural{msgid: id, msgstr: forms} <- po.messages,
          Enum.any?(forms, fn {_, s} -> IO.iodata_to_binary(s) == "" end),
          do: IO.iodata_to_binary(id)

    assert open == []
  end
end
