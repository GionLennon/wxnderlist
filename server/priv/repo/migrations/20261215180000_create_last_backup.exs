defmodule Wx.Repo.Migrations.CreateLastBackup do
  use Ecto.Migration

  # When bin/self-host last backed the server up (Wx.LastBackup): one row, or none.
  def change do
    create table(:last_backup, primary_key: false) do
      add :id, :integer, primary_key: true
      add :made_at, :utc_datetime_usec, null: false
      add :bytes, :bigint, null: false
    end

    create constraint(:last_backup, :one_row, check: "id = 1")
  end
end
