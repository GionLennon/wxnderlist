defmodule Wx.Repo.Migrations.CreateLinks do
  use Ecto.Migration

  # Links on a to-do: a web page, an email (message://) or any address, with
  # what the page said about itself when it was added (title, description,
  # image, site) and optionally a snapshot (a file on the same to-do). Like
  # subtasks they copy list_id down and sync as children of the list.
  def change do
    create table(:links, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :task_id, references(:tasks, type: :binary_id), null: false
      add :list_id, references(:lists, type: :binary_id), null: false
      add :url, :text, null: false
      add :title, :text
      add :description, :text
      add :image_url, :text
      add :site_name, :text
      add :snapshot_file_id, :binary_id
      add :position, :text, null: false, collation: "C"
      add :created_by_id, :binary_id, null: false
      add :revision, :bigint, null: false, default: 1
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create index(:links, [:list_id])
    create index(:links, [:task_id])
  end
end
