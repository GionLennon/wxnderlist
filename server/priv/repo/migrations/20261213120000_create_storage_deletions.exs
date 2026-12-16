defmodule Wx.Repo.Migrations.CreateStorageDeletions do
  use Ecto.Migration

  # Bytes still to delete: written in the transaction that deletes the row, gone once storage has deleted them.
  def change do
    create table(:storage_deletions, primary_key: false) do
      add :key, :text, primary_key: true
      add :attempts, :integer, null: false, default: 0
      add :created_at, :utc_datetime_usec, null: false
    end
  end
end
