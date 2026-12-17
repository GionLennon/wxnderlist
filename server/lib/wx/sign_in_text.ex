defmodule Wx.SignInText do
  @moduledoc """
  The sign-in screens' words, the same on every client: read from
  `fixtures/sign_in_text.json` at compile time (WxCore's SignInText passes it too).
  """

  @fixture_path Path.expand("../../../fixtures/sign_in_text.json", __DIR__)
  @external_resource @fixture_path
  @texts @fixture_path |> File.read!() |> Jason.decode!() |> Map.fetch!("texts")

  @doc "A text by its key in the fixture (`\"email_button\"`, `\"tagline\"`…)."
  def text(key), do: Gettext.gettext(WxWeb.Gettext, Map.fetch!(@texts, key))

  @doc "Every text, for the web's translations."
  def all, do: Map.values(@texts)
end
