defmodule Wx.SelfHostedHelpers do
  @moduledoc "A self-hosted server for a test (not async: it's the app's setting), and its people."
  import ExUnit.Callbacks, only: [on_exit: 1]

  @doc "Turns `SELF_HOSTED` on for the rest of this test."
  def self_host do
    before = Application.get_env(:wxnderlist, :self_hosted, false)
    Application.put_env(:wxnderlist, :self_hosted, true)
    on_exit(fn -> Application.put_env(:wxnderlist, :self_hosted, before) end)
  end

  @doc "Sets an app setting for the rest of this test."
  def setting(key, value) do
    before = Application.fetch_env(:wxnderlist, key)
    Application.put_env(:wxnderlist, key, value)
    on_exit(fn -> if match?({:ok, _}, before), do: Application.put_env(:wxnderlist, key, elem(before, 1)), else: Application.delete_env(:wxnderlist, key) end)
  end

  @doc "Adds a person, as the command line does."
  def person!(name, opts \\ []) do
    {:ok, %{person: person}} = Wx.People.add(:command_line, "#{String.downcase(name)}@example.com", name, opts)
    person
  end

  def admin!(name), do: person!(name, admin: true)
end
