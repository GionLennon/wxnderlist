defmodule Wx.Repo.Migrations.CreateMixedLists do
  use Ecto.Migration

  # Mixed lists: a list may hold notes, links and files beside to-dos. An item
  # is a task row with a kind (to-do, note, link, file); links carry a URL.
  # Items in a list can be linked to each other (item_links, a list child).
  def change do
    alter table(:lists) do
      add :mixed, :boolean, null: false, default: false
    end

    alter table(:tasks) do
      add :kind, :text, null: false, default: "todo"
      add :url, :text
    end

    create constraint(:tasks, :tasks_kind, check: "kind IN ('todo', 'note', 'link', 'file')")
    create constraint(:tasks, :tasks_only_todos_complete, check: "kind = 'todo' OR completed = false")

    create table(:item_links, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :task_id, references(:tasks, type: :binary_id), null: false
      add :other_task_id, references(:tasks, type: :binary_id), null: false
      add :list_id, references(:lists, type: :binary_id), null: false
      add :created_by_id, :binary_id, null: false
      add :revision, :bigint, null: false, default: 1
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create index(:item_links, [:list_id])
    create index(:item_links, [:task_id])
    create index(:item_links, [:other_task_id])
  end
end
