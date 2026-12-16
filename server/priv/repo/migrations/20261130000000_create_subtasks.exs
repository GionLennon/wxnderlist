defmodule Wx.Repo.Migrations.CreateSubtasks do
  use Ecto.Migration

  # Subtasks: a title and a checkbox under a to-do, one level deep, ordered by
  # a fractional position. Like notes and comments they copy list_id down and
  # sync as children of the list.
  def change do
    create table(:subtasks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :task_id, references(:tasks, type: :binary_id), null: false
      add :list_id, references(:lists, type: :binary_id), null: false
      add :title, :text, null: false
      add :completed, :boolean, null: false, default: false
      add :position, :text, null: false, collation: "C"
      add :created_by_id, :binary_id, null: false
      add :revision, :bigint, null: false, default: 1
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create index(:subtasks, [:list_id])
    create index(:subtasks, [:task_id])
  end
end
