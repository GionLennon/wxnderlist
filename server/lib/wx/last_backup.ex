defmodule Wx.LastBackup do
  @moduledoc """
  When `bin/self-host backup` last made a backup of a self-hosted server, and its size. One row,
  or none. A restored server starts without one: the backup it came from was the old server's.
  """
  use Ecto.Schema
  alias Wx.Repo

  @primary_key {:id, :integer, autogenerate: false}
  schema "last_backup" do
    field :made_at, :utc_datetime_usec
    field :bytes, :integer
  end

  @old_days 7

  @doc "The last one (`made_at`, `bytes`), or nil when there has never been one."
  def get, do: Repo.get(__MODULE__, 1)

  @doc "A backup of this size was just made and checked."
  def made(bytes) when is_integer(bytes) and bytes >= 0,
    do: Repo.insert!(%__MODULE__{id: 1, made_at: DateTime.utc_now(), bytes: bytes}, on_conflict: {:replace, [:made_at, :bytes]}, conflict_target: :id)

  def forget do
    Repo.delete_all(__MODULE__)
    :ok
  end

  @doc """
  `:ok`, `:old` (more than a week), or with no backup at all `:new` in the server's first week and
  `:never` after it. A server begins with its first account.
  """
  def state(last \\ get(), now \\ DateTime.utc_now())

  def state(nil, now) do
    first = Repo.aggregate(Wx.User, :min, :created_at)
    if is_nil(first) or DateTime.diff(now, first, :day) < @old_days, do: :new, else: :never
  end

  def state(%{made_at: at}, now), do: if(DateTime.diff(now, at, :day) >= @old_days, do: :old, else: :ok)
end
