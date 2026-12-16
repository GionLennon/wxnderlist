defmodule Wx.Repo.Migrations.CreateInviteLinks do
  use Ecto.Migration

  # Invite links: anyone who opens one signs in, then joins the list or the
  # shared folder with the link's role. One live link per list or folder;
  # turning it off or replacing it kills the old token. Online-only (not part
  # of the sync tree), so one table serves both kinds of target.
  def change do
    create table(:invite_links, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :token, :text, null: false
      add :list_id, references(:lists, type: :binary_id)
      add :shared_folder_id, references(:shared_folders, type: :binary_id)
      add :role, :text, null: false, default: "editor"
      add :created_by_id, :binary_id, null: false
      add :revoked_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create unique_index(:invite_links, [:token])
    create unique_index(:invite_links, [:list_id], where: "revoked_at IS NULL AND list_id IS NOT NULL", name: :invite_links_one_live_per_list)
    create unique_index(:invite_links, [:shared_folder_id], where: "revoked_at IS NULL AND shared_folder_id IS NOT NULL", name: :invite_links_one_live_per_folder)
    create constraint(:invite_links, :invite_links_one_target, check: "(list_id IS NULL) <> (shared_folder_id IS NULL)")
  end
end
