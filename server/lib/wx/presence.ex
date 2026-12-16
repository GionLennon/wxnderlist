defmodule Wx.Presence do
  @moduledoc """
  Who has a list open right now, which item each has open (the "A ···"
  pill on its row), and whether they're idle (the copy is in the background
  or nobody has touched it for a while). Ephemeral: nothing is stored or
  synced; each open copy (an app's list channel, a LiveView page) tracks
  itself on `list:<id>`.
  """
  use Phoenix.Presence, otp_app: :wxnderlist, pubsub_server: Wx.PubSub

  def topic(list_id), do: "list:" <> list_id

  @doc """
  One entry per person: `%{user_id, open, idle}`. `open` is an item id any of
  their copies has open, or nil; `idle` is true only when every copy is idle.
  """
  def summary(list_id) do
    for {user_id, %{metas: metas}} <- list(topic(list_id)) do
      %{user_id: user_id, open: Enum.find_value(metas, & &1[:open]), idle: Enum.all?(metas, &(&1[:idle] == true))}
    end
    |> Enum.sort_by(& &1.user_id)
  end
end
