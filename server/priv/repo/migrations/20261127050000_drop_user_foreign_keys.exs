defmodule Wx.Repo.Migrations.DropUserForeignKeys do
  use Ecto.Migration

  # Inserting a row that references a user makes Postgres take a share lock on
  # that user's row for the foreign-key check. Every write then bumps the user
  # (an exclusive lock), so two transactions upgrading on the same user can
  # deadlock: each holds the share lock the other's exclusive lock waits for.
  # The convergence harness found this. Users are never hard-deleted (only
  # soft-deleted), so these foreign keys add no safety; drop them.
  @references [
    {:list_memberships, :user_id},
    {:folder_memberships, :user_id},
    {:private_folders, :user_id},
    {:list_preferences, :user_id},
    {:settings, :user_id},
    {:reminders, :user_id},
    {:read_markers, :user_id},
    {:comments, :author_id},
    {:files, :uploader_id}
  ]

  def up do
    for {table, column} <- @references do
      execute "ALTER TABLE #{table} DROP CONSTRAINT IF EXISTS #{table}_#{column}_fkey"
    end
  end

  def down do
    for {table, column} <- @references do
      execute "ALTER TABLE #{table} ADD CONSTRAINT #{table}_#{column}_fkey FOREIGN KEY (#{column}) REFERENCES users(id)"
    end
  end
end
