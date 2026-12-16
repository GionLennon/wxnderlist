defmodule Wx.Repo.Migrations.CreateListItems do
  use Ecto.Migration

  # Notes, comments and files belong to a to-do but sync as children of its
  # list (they copy list_id down), so editing one bumps the list, not the to-do.
  defp common do
    add :task_id, references(:tasks, type: :binary_id), null: false
    add :list_id, references(:lists, type: :binary_id), null: false
    add :revision, :bigint, null: false, default: 1
    add :deleted_at, :utc_datetime_usec
    timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
  end

  def change do
    create table(:notes, primary_key: false) do
      add :id, :binary_id, primary_key: true
      # An Automerge document. The server never parses it.
      add :body, :binary, null: false
      # Projections computed by the saving client.
      add :plain_text, :text, null: false, default: ""
      add :checklist, {:array, :map}, null: false, default: []
      add :checklist_total, :integer, null: false, default: 0
      add :checklist_done, :integer, null: false, default: 0
      add :created_by_id, :binary_id
      common()
    end

    create table(:comments, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :author_id, references(:users, type: :binary_id), null: false
      add :text, :text, null: false
      add :edited_at, :utc_datetime_usec
      common()
    end

    create table(:files, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :uploader_id, references(:users, type: :binary_id), null: false
      add :name, :text, null: false
      add :content_type, :text, null: false
      add :byte_size, :bigint, null: false
      add :storage_key, :text, null: false
      add :state, :text, null: false, default: "pending"
      common()
    end

    for table <- [:notes, :comments, :files] do
      create index(table, [:list_id])
      create index(table, [:task_id])
    end

    create constraint(:files, :state_is_known, check: "state IN ('pending', 'ready')")
  end
end
