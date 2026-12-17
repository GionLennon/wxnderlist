defmodule Wx.ListIcons do
  @moduledoc """
  The icons and colours a list or folder can have. The names and colour keys are
  fixtures/list-icons.json (written by bin/gen-list-icons from Lucide; WxCore's
  `ListIcons` reads the same data). An icon or colour is stored as its key; nil
  means none picked.
  """

  @fixture Path.expand("../../../fixtures/list-icons.json", __DIR__)
  @external_resource @fixture
  @data @fixture |> File.read!() |> Jason.decode!()

  @icons @data["icons"] |> Enum.map(& &1["name"]) |> MapSet.new()
  @colors @data["colors"] |> Enum.map(& &1["key"]) |> MapSet.new()

  def icons, do: Enum.map(@data["icons"], & &1["name"])
  def colors, do: Enum.map(@data["colors"], & &1["key"])
  def valid_icon?(name), do: MapSet.member?(@icons, name)
  def valid_color?(key), do: MapSet.member?(@colors, key)

  @doc """
  Checks `:icon` and `:color` in a changeset: each is nil (none) or a known key. An empty
  string from a client clears it, like nil does.
  """
  def validate(changeset) do
    changeset
    |> Ecto.Changeset.update_change(:icon, &blank_to_nil/1)
    |> Ecto.Changeset.update_change(:color, &blank_to_nil/1)
    |> check(:icon, &valid_icon?/1)
    |> check(:color, &valid_color?/1)
  end

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(v), do: v

  defp check(changeset, field, valid?) do
    case Ecto.Changeset.get_change(changeset, field) do
      nil -> changeset
      value -> if valid?.(value), do: changeset, else: Ecto.Changeset.add_error(changeset, field, "is not one of the choices")
    end
  end
end
