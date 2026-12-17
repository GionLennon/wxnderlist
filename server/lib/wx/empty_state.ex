defmodule Wx.EmptyState do
  @moduledoc """
  The line an empty Inbox or smart list shows above its ruled lines: what shows up
  there and how something gets there. The same words on every client: read from
  `fixtures/empty_states.json` at compile time (WxCore's EmptyState passes it too).
  """

  @fixture_path Path.expand("../../../fixtures/empty_states.json", __DIR__)
  @external_resource @fixture_path
  @texts @fixture_path |> File.read!() |> Jason.decode!() |> Map.fetch!("texts")

  @doc "The line for the Inbox (`:inbox`) or a smart list (its kind, as in the URL); nil for anything else."
  def text(:inbox), do: translate(@texts["inbox"])
  def text(kind) when is_binary(kind) and kind != "inbox", do: translate(@texts[kind])
  def text(_), do: nil

  # The web's language (`WxWeb.Locale`); English everywhere else.
  defp translate(nil), do: nil
  defp translate(text), do: Gettext.gettext(WxWeb.Gettext, text)

  @doc "Every line, for the web's translations."
  def all, do: Map.values(@texts)
end
