defmodule Wx.SignInName do
  @moduledoc """
  A plausible name from an email address (or a name the server keeps), or nil when
  it looks machine-made: letters only, one to three words split at ".", "_" or
  spaces, each starting with a capital (a hyphen stays inside a word). Digits, plus
  tags, very short or vowel-less words, role and device words, and Apple's private
  relay addresses give nil. A new account is named with it (else the address's part
  before the @), and the name step offers only what it gives. The same rule as
  WxCore's SignInName.guess (`fixtures/sign_in_name.json`).
  """

  @role_words ~w(account accounts admin android billing contact dev email hello help hi inbox info ipad iphone mac mail me news noreply office phone postmaster reply root sales service support team test user web webmaster)

  def guess(input) when is_binary(input) do
    text = String.trim(input)

    {local, domain} =
      case String.split(text, "@", parts: 2) do
        [local, domain] -> {local, domain}
        [local] -> {local, nil}
      end

    words = String.split(local, [".", "_", " "])

    cond do
      domain && String.downcase(domain) == "privaterelay.appleid.com" -> nil
      local == "" or length(words) > 3 -> nil
      not Enum.all?(words, &word?/1) -> nil
      not Enum.any?(words, &(String.length(&1) >= 2)) -> nil
      true -> Enum.map_join(words, " ", &capitalize_word/1)
    end
  end

  def guess(_), do: nil

  defp word?(word) do
    lower = String.downcase(word)

    word != "" and String.length(word) <= 20 and not String.starts_with?(word, "-") and not String.ends_with?(word, "-") and
      String.match?(word, ~r/^[\p{L}-]+$/u) and lower not in @role_words and
      not (String.match?(lower, ~r/^[a-z]{4,}$/) and not String.match?(lower, ~r/[aeiouy]/))
  end

  defp capitalize_word(word) do
    word |> String.split("-") |> Enum.map_join("-", fn part -> {first, rest} = String.split_at(part, 1); String.upcase(first) <> rest end)
  end
end
