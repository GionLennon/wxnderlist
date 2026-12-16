defmodule Wx.ListTitle do
  @moduledoc """
  A list titled with an emoji first ("🏡 Home") shows that emoji as its icon and
  the rest as its name ("Home"), in the sidebar. The same rule as WxCore's
  `ListTitle`; both pass fixtures/list_titles.json.
  """

  @presentation ~r/^\p{Emoji_Presentation}/u
  @emoji ~r/^\p{Emoji}/u
  @modifier ~r/\p{Emoji_Modifier}/u

  @doc """
  `{emoji, name}`: the emoji the title starts with and the name after it
  (whitespace at its start dropped), or `{nil, title}`. A title that's only an
  emoji stays as it is: it'd have no name.
  """
  def split(title) when is_binary(title) do
    with first when is_binary(first) <- String.first(title),
         true <- emoji?(first),
         name = title |> String.replace_prefix(first, "") |> String.trim_leading(),
         false <- name == "" do
      {first, name}
    else
      _ -> {nil, title}
    end
  end

  def split(_), do: {nil, ""}

  # An emoji drawn as a picture: one shown that way by default (🏡), or one made
  # so with more after it (❤️, 1️⃣, 👍🏽, 🏳️‍🌈). Not a digit, # or ©.
  defp emoji?(grapheme) do
    case String.codepoints(grapheme) do
      [first | rest] ->
        Regex.match?(@presentation, first) or
          (Regex.match?(@emoji, first) and Enum.any?(rest, &(&1 in ["️", "⃣", "‍"] or Regex.match?(@modifier, &1))))

      [] ->
        false
    end
  end
end
