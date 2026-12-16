defmodule Wx.StartingPlace do
  @moduledoc """
  Where a new account starts on the web (and the Mac, WxCore's StartingPlace): the
  Inbox when something's in it, else the first other list with to-dos (the Welcome
  list), else the Inbox. Nil while there's no Inbox. The same rule on both
  (`fixtures/starting_place.json`).
  """

  import Ecto.Query

  @doc "The list to open, from lists in sidebar order: `%{id, is_inbox, open}` (open: its open to-dos)."
  def for_new_account(lists) do
    case Enum.find(lists, & &1.is_inbox) do
      nil -> nil
      %{open: open, id: id} when open > 0 -> id
      inbox -> Enum.find_value(lists, inbox.id, &(not &1.is_inbox and &1.open > 0 and &1.id))
    end
  end

  @doc "The web app's path for a new account's first screen: `/app/lists/<id>`, or `/app`."
  def path(%Wx.User{id: user_id}) do
    lists =
      Wx.Repo.all(
        from l in Wx.List,
          where: l.created_by_id == ^user_id and is_nil(l.deleted_at),
          order_by: [desc: l.is_inbox, asc: fragment("? COLLATE \"C\"", l.position)],
          select: %{id: l.id, is_inbox: l.is_inbox}
      )

    ids = Enum.map(lists, & &1.id)

    open =
      Map.new(Wx.Repo.all(from t in Wx.Task, where: t.list_id in ^ids and is_nil(t.deleted_at) and not t.completed, group_by: t.list_id, select: {t.list_id, count()}))

    lists = Enum.map(lists, &Map.put(&1, :open, Map.get(open, &1.id, 0)))

    case for_new_account(lists) do
      nil -> "/app"
      id -> "/app/lists/#{id}"
    end
  end
end
