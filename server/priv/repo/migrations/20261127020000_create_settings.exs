defmodule Wx.Repo.Migrations.CreateSettings do
  use Ecto.Migration

  # Key/value preferences, synced across a user's devices.
  def change do
    create table(:settings, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id), null: false
      add :key, :text, null: false
      add :value, :text, null: false
      add :revision, :bigint, null: false, default: 1
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create unique_index(:settings, [:user_id, :key], where: "deleted_at IS NULL", name: :settings_live_user_key_index)
  end
end
