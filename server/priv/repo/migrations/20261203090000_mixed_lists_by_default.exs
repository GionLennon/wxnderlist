defmodule Wx.Repo.Migrations.MixedListsByDefault do
  use Ecto.Migration

  # Lists hold notes, links and files beside to-dos unless they're set to
  # "To-dos only". Every list becomes mixed (nothing changes for a list of
  # only to-dos: it shows no filter pills). Each changed list and everything
  # above it (shared folder, memberships, members, roots) goes up one
  # revision, so every client's next walk fetches the change.
  def up do
    alter table(:lists) do
      modify :mixed, :boolean, null: false, default: true
    end

    execute "CREATE TEMP TABLE changed_lists AS SELECT id, shared_folder_id FROM lists WHERE mixed = false AND deleted_at IS NULL"
    execute "UPDATE lists SET mixed = true, revision = revision + 1, updated_at = now() WHERE id IN (SELECT id FROM changed_lists)"

    execute "UPDATE shared_folders SET revision = revision + 1, updated_at = now() WHERE id IN (SELECT shared_folder_id FROM changed_lists)"

    execute """
    CREATE TEMP TABLE changed_members AS
      SELECT user_id FROM list_memberships WHERE deleted_at IS NULL AND list_id IN (SELECT id FROM changed_lists)
      UNION
      SELECT user_id FROM folder_memberships WHERE deleted_at IS NULL AND shared_folder_id IN (SELECT shared_folder_id FROM changed_lists)
    """

    execute "UPDATE list_memberships SET revision = revision + 1, updated_at = now() WHERE deleted_at IS NULL AND list_id IN (SELECT id FROM changed_lists)"

    execute "UPDATE folder_memberships SET revision = revision + 1, updated_at = now() WHERE deleted_at IS NULL AND shared_folder_id IN (SELECT shared_folder_id FROM changed_lists)"

    execute "UPDATE users SET revision = revision + 1, updated_at = now() WHERE id IN (SELECT user_id FROM changed_members)"
    execute "UPDATE roots SET revision = revision + 1, updated_at = now() WHERE id IN (SELECT root_id FROM users WHERE id IN (SELECT user_id FROM changed_members))"

    execute "DROP TABLE changed_members"
    execute "DROP TABLE changed_lists"
  end

  def down do
    alter table(:lists) do
      modify :mixed, :boolean, null: false, default: false
    end
  end
end
