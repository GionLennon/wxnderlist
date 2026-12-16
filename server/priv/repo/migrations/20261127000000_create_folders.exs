defmodule Wx.Repo.Migrations.CreateFolders do
  use Ecto.Migration

  defp synced_columns do
    add :revision, :bigint, null: false, default: 1
    add :deleted_at, :utc_datetime_usec
    timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
  end

  defp collate_c(table, column) do
    execute(
      ~s(ALTER TABLE #{table} ALTER COLUMN #{column} TYPE text COLLATE "C"),
      ~s(ALTER TABLE #{table} ALTER COLUMN #{column} TYPE text)
    )
  end

  def change do
    # Per-person sidebar grouping. Grants nothing.
    create table(:private_folders, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id), null: false
      add :title, :text, null: false
      add :sidebar_position, :text, null: false
      synced_columns()
    end

    collate_c(:private_folders, :sidebar_position)
    create index(:private_folders, [:user_id])

    # A container that grants access to every list in it.
    create table(:shared_folders, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :title, :text, null: false
      add :created_by_id, :binary_id
      synced_columns()
    end

    create table(:folder_memberships, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id), null: false
      add :shared_folder_id, references(:shared_folders, type: :binary_id), null: false
      add :role, :text, null: false
      add :can_invite, :boolean, null: false, default: false
      add :status, :text, null: false
      add :invited_by_id, :binary_id
      add :sidebar_position, :text, null: false
      add :created_by_id, :binary_id
      synced_columns()
    end

    collate_c(:folder_memberships, :sidebar_position)

    create unique_index(:folder_memberships, [:user_id, :shared_folder_id],
             where: "deleted_at IS NULL",
             name: :folder_memberships_live_user_folder_index
           )

    create index(:folder_memberships, [:shared_folder_id])

    create constraint(:folder_memberships, :role_is_known,
             check: "role IN ('owner', 'editor', 'commenter', 'viewer')"
           )

    create constraint(:folder_memberships, :status_is_known,
             check: "status IN ('pending', 'accepted')"
           )

    # The columns already exist; now they point at real tables.
    alter table(:lists) do
      modify :shared_folder_id, references(:shared_folders, type: :binary_id),
        from: :binary_id
    end

    create index(:lists, [:shared_folder_id])

    alter table(:list_memberships) do
      modify :private_folder_id, references(:private_folders, type: :binary_id),
        from: :binary_id
    end

    # A list is shared directly (list_memberships) or through its shared
    # folder, never both. Writes delete one before creating the other.
    execute(
      """
      CREATE FUNCTION list_memberships_not_in_shared_folder() RETURNS trigger AS $$
      BEGIN
        IF NEW.deleted_at IS NULL AND EXISTS (
          SELECT 1 FROM lists WHERE id = NEW.list_id AND shared_folder_id IS NOT NULL
        ) THEN
          RAISE EXCEPTION 'list % is in a shared folder and cannot have list memberships', NEW.list_id
            USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
      """,
      "DROP FUNCTION list_memberships_not_in_shared_folder()"
    )

    execute(
      """
      CREATE TRIGGER list_memberships_not_in_shared_folder
      BEFORE INSERT OR UPDATE ON list_memberships
      FOR EACH ROW EXECUTE FUNCTION list_memberships_not_in_shared_folder();
      """,
      "DROP TRIGGER list_memberships_not_in_shared_folder ON list_memberships"
    )

    execute(
      """
      CREATE FUNCTION lists_in_shared_folder_have_no_memberships() RETURNS trigger AS $$
      BEGIN
        IF NEW.shared_folder_id IS NOT NULL AND EXISTS (
          SELECT 1 FROM list_memberships WHERE list_id = NEW.id AND deleted_at IS NULL
        ) THEN
          RAISE EXCEPTION 'list % still has list memberships', NEW.id
            USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
      """,
      "DROP FUNCTION lists_in_shared_folder_have_no_memberships()"
    )

    execute(
      """
      CREATE TRIGGER lists_in_shared_folder_have_no_memberships
      BEFORE INSERT OR UPDATE OF shared_folder_id ON lists
      FOR EACH ROW EXECUTE FUNCTION lists_in_shared_folder_have_no_memberships();
      """,
      "DROP TRIGGER lists_in_shared_folder_have_no_memberships ON lists"
    )
  end
end
