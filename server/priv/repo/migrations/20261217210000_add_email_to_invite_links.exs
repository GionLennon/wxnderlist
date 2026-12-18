defmodule Wx.Repo.Migrations.AddEmailToInviteLinks do
  use Ecto.Migration

  # An invitation emailed to an address with no account is a link of its own: for that address,
  # used once (Wx.InviteLinks.or_email/4). The list's shared link has neither, and stays one per list or folder.
  def up do
    alter table(:invite_links) do
      add :email, :string
      add :used_at, :utc_datetime_usec
    end

    create index(:invite_links, [:created_by_id, :created_at], where: "email IS NOT NULL")
    create index(:invite_links, [:email, :created_at], where: "email IS NOT NULL")

    drop index(:invite_links, [:list_id], name: :invite_links_one_live_per_list)
    drop index(:invite_links, [:shared_folder_id], name: :invite_links_one_live_per_folder)
    create unique_index(:invite_links, [:list_id], where: "revoked_at IS NULL AND list_id IS NOT NULL AND email IS NULL", name: :invite_links_one_live_per_list)
    create unique_index(:invite_links, [:shared_folder_id], where: "revoked_at IS NULL AND shared_folder_id IS NOT NULL AND email IS NULL", name: :invite_links_one_live_per_folder)
  end

  def down do
    execute "DELETE FROM invite_links WHERE email IS NOT NULL"
    drop index(:invite_links, [:list_id], name: :invite_links_one_live_per_list)
    drop index(:invite_links, [:shared_folder_id], name: :invite_links_one_live_per_folder)
    create unique_index(:invite_links, [:list_id], where: "revoked_at IS NULL AND list_id IS NOT NULL", name: :invite_links_one_live_per_list)
    create unique_index(:invite_links, [:shared_folder_id], where: "revoked_at IS NULL AND shared_folder_id IS NOT NULL", name: :invite_links_one_live_per_folder)
    drop index(:invite_links, [:email, :created_at])
    drop index(:invite_links, [:created_by_id, :created_at])

    alter table(:invite_links) do
      remove :email
      remove :used_at
    end
  end
end
