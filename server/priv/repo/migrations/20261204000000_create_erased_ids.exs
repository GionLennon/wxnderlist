defmodule Wx.Repo.Migrations.CreateErasedIds do
  use Ecto.Migration

  # Ids of erased rows (and nothing else about them), so a device that was away
  # can't bring one back by sending its create again (Wx.DeletedAtSweeper).
  def change do
    create table(:erased_ids, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :erased_at, :utc_datetime_usec, null: false
    end

    create index(:erased_ids, [:erased_at])
    for t <- ~w(tasks lists)a, do: create(index(t, [:deleted_at], where: "deleted_at IS NOT NULL", name: :"#{t}_deleted_index"))
  end
end
