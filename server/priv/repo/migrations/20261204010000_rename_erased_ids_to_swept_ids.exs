defmodule Wx.Repo.Migrations.RenameErasedIdsToSweptIds do
  use Ecto.Migration

  # deleted_at sweeping is what we call it (Wx.DeletedAtSweeper).
  def change do
    rename table(:erased_ids), to: table(:swept_ids)
    rename table(:swept_ids), :erased_at, to: :swept_at
    execute "ALTER INDEX erased_ids_erased_at_index RENAME TO swept_ids_swept_at_index",
            "ALTER INDEX swept_ids_swept_at_index RENAME TO erased_ids_erased_at_index"
    execute "ALTER INDEX erased_ids_pkey RENAME TO swept_ids_pkey", "ALTER INDEX swept_ids_pkey RENAME TO erased_ids_pkey"
  end
end
