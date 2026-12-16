defmodule Wx.Repo.Migrations.CreateListPreferences do
  use Ecto.Migration

  # One person's view of one list: how they sort it, and their private manual order.
  def change do
    create table(:list_preferences, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id), null: false
      add :list_id, references(:lists, type: :binary_id), null: false
      add :sort, :text, null: false, default: "shared"
      add :manual_order, {:array, :binary_id}, null: false, default: []
      add :revision, :bigint, null: false, default: 1
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create unique_index(:list_preferences, [:user_id, :list_id],
             where: "deleted_at IS NULL",
             name: :list_preferences_live_user_list_index
           )

    create constraint(:list_preferences, :sort_is_known, check: "sort IN ('shared', 'alpha', 'recent', 'manual')")
  end
end
