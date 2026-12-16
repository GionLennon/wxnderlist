defmodule Wx.Repo.Migrations.CreatePages do
  use Ecto.Migration

  # A to-do's page: one Automerge document per to-do (same shape as a note:
  # one text object at the root key "text") that places the to-do's subtasks,
  # files, links and notes with embed lines. Like notes it copies list_id down
  # and syncs as a child of the list. At most one live page per to-do.
  def change do
    create table(:pages, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :task_id, references(:tasks, type: :binary_id), null: false
      add :list_id, references(:lists, type: :binary_id), null: false
      add :body, :binary, null: false
      add :plain_text, :text, null: false, default: ""
      add :created_by_id, :binary_id, null: false
      add :revision, :bigint, null: false, default: 1
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create index(:pages, [:list_id])
    create unique_index(:pages, [:task_id], where: "deleted_at IS NULL", name: :pages_one_live_per_task)
  end
end
