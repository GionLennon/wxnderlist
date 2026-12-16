defmodule Wx.Repo.Migrations.CreateHistory do
  use Ecto.Migration

  def change do
    # History for people (not sync): a snapshot of each changed to-do, list,
    # note, comment or file after every write, with who made the change.
    create table(:history, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :entity, :string, null: false
      add :entity_id, :binary_id, null: false
      add :list_id, :binary_id
      add :task_id, :binary_id
      add :actor_id, :binary_id
      add :data, :map, null: false
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end

    create index(:history, [:entity_id, :id])
    create index(:history, [:list_id, :id])
    create index(:history, [:task_id, :id])
  end
end
