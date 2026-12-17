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
  use Gettext, backend: WxWeb.Gettext
  import Ecto.Query

  @aisles [
    {"produce", gettext_noop("Produce")},
    {"bakery", gettext_noop("Bakery")},
    {"dairy", gettext_noop("Dairy & eggs")},
    {"meat", gettext_noop("Meat & fish")},
    {"frozen", gettext_noop("Frozen")},
    {"pantry", gettext_noop("Pantry")},
    {"drinks", gettext_noop("Drinks")},
    {"household", gettext_noop("Household")},
    {"personal", gettext_noop("Personal care")},
    {"other", gettext_noop("Other")}
  ]

  @ids Enum.map(@aisles, &elem(&1, 0))

  def ids, do: @ids
  def label(id), do: Gettext.gettext(WxWeb.Gettext, Enum.find_value(@aisles, "Other", fn {i, l} -> i == id && l end))
  def rank(id), do: Enum.find_index(@ids, &(&1 == id)) || length(@ids) - 1
  def valid?(id), do: id in @ids


  @names (for {aisle, words} <- Wx.AisleWords.names(), word <- words, form <- Wx.AisleWords.forms(String.replace(word, "_", " ")), into: %{}, do: {form, aisle})

  # Longest first, so a longer head is not lost to a shorter one.
  @heads (for {aisle, heads} <- Wx.AisleWords.heads(), head <- heads, form <- Wx.AisleWords.forms(head), do: {form, aisle}) |> Enum.sort_by(&(-String.length(elem(&1, 0))))

  # Plural and other endings a name may have on top of the listed word ("Tomaten", "Eier").
  @endings ["", "n", "en", "e", "s", "er", "es"]

  @noise ~w(bio frisch frische frischer grosse grosser kleine kleiner)

  @doc "The aisle a name suggests, or nil."
  def guess(title) when is_binary(title) do
    # Typed with umlauts or spelled out, with or without accents: both readings are tried.
    [title, Wx.AisleWords.spelled(title)]
    |> Enum.map(&words/1)
    |> Enum.uniq()
    |> then(fn readings -> Enum.find_value(readings, &whole/1) || Enum.find_value(readings, &compound/1) end)
  end

  def guess(_), do: nil

  defp words(text), do: text |> Wx.Reuse.key() |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true) |> Enum.reject(&(&1 in @noise))

  # Whole names first: two or three words in a row, then single words, with their endings.
  defp whole(words) do
    Enum.find_value(3..1//-1, fn n ->
      words |> Enum.chunk_every(n, 1, :discard) |> Enum.find_value(&lookup(Enum.join(&1, " ")))
    end)
  end

  defp lookup(phrase) do
    Enum.find_value(@endings, fn
      "" -> Map.get(@names, phrase)
      e -> String.ends_with?(phrase, e) && String.length(phrase) > String.length(e) + 2 && Map.get(@names, String.replace_suffix(phrase, e, ""))
    end)
  end

  # Then the end of a compound word ("Kaffeerahm" ends in "rahm").
  defp compound(words) do
    Enum.find_value(words, fn word ->
      Enum.find_value(@heads, fn {head, aisle} -> String.length(word) > String.length(head) + 1 and String.ends_with?(word, head) && aisle end)
    end)
  end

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
