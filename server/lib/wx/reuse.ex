defmodule Wx.Reuse do
  @moduledoc """
  A shopping list keeps what was ticked as its catalogue: adding a name that is already there
  brings the ticked to-do back (or points at the open one) instead of adding it twice.

  Two names are the same when they match ignoring case, accents, spaces at the edges and in
  the middle, and one full stop at the end ("Milch", " milch. ", "MILCH" and "Mılch" alike).
  """
  import Ecto.Query
  alias Wx.Repo

  @doc "The comparison key of a name."
  def key(title) when is_binary(title) do
    title
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.downcase()
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
    |> String.replace_suffix(".", "")
    |> String.trim()
  end

  @doc "The to-do in the list with this name: an open one first, else a ticked one, else nil."
  def find(list_id, title) do
    k = key(title)

    if k == "" do
      nil
    else
      tasks = Repo.all(from t in Wx.Task, where: t.list_id == ^list_id and t.kind == "todo" and is_nil(t.deleted_at) and not is_nil(t.title))
      matches = Enum.filter(tasks, &(key(&1.title) == k))
      Enum.find(matches, &(not &1.completed)) || List.first(matches)
    end
  end

  @doc "Titles of the ticked to-dos, each name once (the suggestions while typing)."
  def catalogue(list_id) do
    Repo.all(from t in Wx.Task, where: t.list_id == ^list_id and t.kind == "todo" and t.completed and is_nil(t.deleted_at), order_by: [desc: t.updated_at], select: t.title)
    |> Enum.uniq_by(&key/1)
  end
end
