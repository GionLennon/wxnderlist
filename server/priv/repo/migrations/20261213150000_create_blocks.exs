defmodule Wx.Repo.Migrations.CreateBlocks do
  use Ecto.Migration

  # Someone a person has blocked (Wx.Blocks, docs/features.md, Report and block): their invitations
  # don't reach the blocker. Belongs to the blocker alone and syncs under their root.
  # No foreign keys to users (20261127050000_drop_user_foreign_keys explains why).
  def change do
    create table(:blocks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, :binary_id, null: false
      add :blocked_user_id, :binary_id, null: false
      add :revision, :bigint, null: false, default: 1
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create unique_index(:blocks, [:user_id, :blocked_user_id], where: "deleted_at IS NULL", name: :blocks_live_user_blocked_index)
    # Account deletion removes the blocks naming the account that leaves.
    create index(:blocks, [:blocked_user_id])
  end
end
