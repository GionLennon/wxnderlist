defmodule Wx.Repo.Migrations.CreateSyncCore do
  use Ecto.Migration

  # Columns every synced entity has. `revision` starts at 1 on the server;
  # clients use 0 for "created locally, not synced yet".
  defp synced_columns do
    add :revision, :bigint, null: false, default: 1
    add :deleted_at, :utc_datetime_usec
    timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
  end

  # Fractional-index keys must compare bytewise.
  defp collate_c(table, column) do
    execute(
      ~s(ALTER TABLE #{table} ALTER COLUMN #{column} TYPE text COLLATE "C"),
      ~s(ALTER TABLE #{table} ALTER COLUMN #{column} TYPE text)
    )
  end

  def change do
    create table(:roots, primary_key: false) do
      add :id, :binary_id, primary_key: true
      synced_columns()
    end

    create table(:users, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :root_id, references(:roots, type: :binary_id), null: false
      add :name, :text, null: false
      add :email, :text, null: false
      synced_columns()
    end

    create unique_index(:users, [:root_id])
    create unique_index(:users, ["lower(email)"], name: :users_email_index)

    # Server-only: not synced, no revision.
    create table(:api_tokens, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id), null: false
      add :token_hash, :binary, null: false
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end

    create unique_index(:api_tokens, [:token_hash])

    create table(:lists, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :title, :text, null: false
      add :position, :text, null: false
      add :is_inbox, :boolean, null: false, default: false
      add :shared_folder_id, :binary_id
      add :created_by_id, :binary_id
      synced_columns()
    end

    collate_c(:lists, :position)

    create table(:list_memberships, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id), null: false
      add :list_id, references(:lists, type: :binary_id), null: false
      add :role, :text, null: false
      add :can_invite, :boolean, null: false, default: false
      add :status, :text, null: false
      add :invited_by_id, :binary_id
      add :sidebar_position, :text, null: false
      add :private_folder_id, :binary_id
      add :created_by_id, :binary_id
      synced_columns()
    end

    collate_c(:list_memberships, :sidebar_position)

    create unique_index(:list_memberships, [:user_id, :list_id],
             where: "deleted_at IS NULL",
             name: :list_memberships_live_user_list_index
           )

    create index(:list_memberships, [:list_id])

    create constraint(:list_memberships, :role_is_known,
             check: "role IN ('owner', 'editor', 'commenter', 'viewer')"
           )

    create constraint(:list_memberships, :status_is_known,
             check: "status IN ('pending', 'accepted')"
           )

    create table(:tasks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :list_id, references(:lists, type: :binary_id), null: false
      add :title, :text, null: false
      add :position, :text, null: false
      add :starred, :boolean, null: false, default: false
      add :due_date, :date
      add :recurrence_type, :text
      add :recurrence_interval, :integer
      add :completed, :boolean, null: false, default: false
      add :completed_at, :utc_datetime_usec
      add :completed_by_id, :binary_id
      add :next_occurrence_id, :binary_id
      add :assignee_id, :binary_id
      add :assigned_by_id, :binary_id
      add :assigned_at, :utc_datetime_usec
      add :created_by_id, :binary_id
      synced_columns()
    end

    collate_c(:tasks, :position)
    create index(:tasks, [:list_id])

    create constraint(:tasks, :recurrence_type_is_known,
             check: "recurrence_type IS NULL OR recurrence_type IN ('day', 'week', 'month', 'year')"
           )
  end
end
