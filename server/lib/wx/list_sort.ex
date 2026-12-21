defmodule Wx.ListSort do
  @moduledoc """
  How a list's to-dos are sorted for one person (`list_preferences.sort`): the shared order,
  alphabetically, newest first, by due date, or their own order. WxCore's `ListSort` has the same
  rules (fixtures/list_sort.json). A value it doesn't know shows the shared order.
  """

  @values ~w(shared alpha recent due manual)
  def values, do: @values

  @doc "`tasks` in the shared order, sorted by `sort` (`manual_order` for `manual`)."
  def sort(tasks, "alpha", _), do: Enum.sort_by(tasks, &{String.downcase(&1.title), &1.id})
  def sort(tasks, "recent", _), do: Enum.sort_by(tasks, & &1.id, :desc)

  # The earliest date first, no date last; Enum.sort_by is stable, so equal dates keep the shared order.
  def sort(tasks, "due", _), do: Enum.sort_by(tasks, &{is_nil(&1.due_date), &1.due_date && Date.to_iso8601(&1.due_date)})

  def sort(tasks, "manual", order) do
    rank = (order || []) |> Enum.with_index() |> Map.new()
    {ranked, rest} = Enum.split_with(tasks, &Map.has_key?(rank, &1.id))
    Enum.sort_by(ranked, &rank[&1.id]) ++ Enum.sort_by(rest, & &1.id, :desc)
  end

  def sort(tasks, _, _), do: tasks
end
