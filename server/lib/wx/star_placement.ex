defmodule Wx.StarPlacement do
  @moduledoc """
  Where a to-do goes when it's starred or unstarred (fixtures/star_position.json,
  shared with WxCore's StarPlacement). Only open to-dos count.

  - Starring puts it first.
  - Unstarring one of the starred ones at the top of the list puts it right
    after them. One further down (not in that group) stays where it is.
  """

  alias Wx.FractionalIndex

  @doc """
  The new position for `id`, or nil when it stays where it is. `open` is the
  list's open to-dos in order, before the change: `%{id, position, starred}` maps.
  """
  def position(id, starred, open) do
    others = Enum.reject(open, &(&1.id == id))

    if starred do
      if match?([%{id: ^id} | _], open), do: nil, else: between(nil, first_position(others))
    else
      top = Enum.take_while(others, & &1.starred)
      index = Enum.find_index(open, &(&1.id == id))

      in_top? = open |> Enum.take_while(& &1.starred) |> Enum.any?(&(&1.id == id))

      cond do
        not in_top? -> nil
        top == [] -> nil
        index == length(top) -> nil
        true -> between(List.last(top).position, first_position(Enum.drop(others, length(top))))
      end
    end
  end

  @doc """
  Where a new to-do goes when new ones go at the top (the fixture's `new_at_top`): first,
  unless the list begins with starred ones and it isn't starred: right after them. `open`
  is the list's open to-dos in order; `first` its first position (done ones too).
  """
  def new_at_top(starred, open, first) do
    top = if starred, do: [], else: Enum.take_while(open, & &1.starred)

    case List.last(top) do
      nil -> FractionalIndex.key_between!(nil, first)
      last -> between(last.position, first_position(Enum.drop(open, length(top))))
    end
  end

  defp first_position([%{position: p} | _]), do: p
  defp first_position([]), do: nil

  # Equal neighbours can't be split: go just after them (as the apps do).
  defp between(a, b) when is_binary(a) and is_binary(b) and a >= b, do: FractionalIndex.key_between!(a, nil)
  defp between(a, b), do: FractionalIndex.key_between!(a, b)
end
