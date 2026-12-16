defmodule Wx.Repo.Migrations.CreateRemindersAndReadMarkers do
  use Ecto.Migration

  defp synced_columns do
    add :revision, :bigint, null: false, default: 1
    add :deleted_at, :utc_datetime_usec
    timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
  end

  def change do
    # Each person sets their own reminder for a to-do.
    create table(:reminders, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id), null: false
      add :task_id, references(:tasks, type: :binary_id), null: false
      add :remind_at, :utc_datetime_usec, null: false
      synced_columns()
    end

    create unique_index(:reminders, [:user_id, :task_id], where: "deleted_at IS NULL", name: :reminders_live_user_task_index)
    create index(:reminders, [:remind_at], where: "deleted_at IS NULL")

    # How far one person has read a to-do's comments.
    create table(:read_markers, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id), null: false
      add :task_id, references(:tasks, type: :binary_id), null: false
      add :read_through_id, :binary_id, null: false
      synced_columns()
    end

    create unique_index(:read_markers, [:user_id, :task_id], where: "deleted_at IS NULL", name: :read_markers_live_user_task_index)
  end
end
