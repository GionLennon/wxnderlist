defmodule Wx.Repo.Migrations.AddParentToPrivateFolders do
  use Ecto.Migration

  # A private folder inside another one (the web sidebar draws it; the apps ignore the field and
  # list it at the top). Nil: a top-level folder, as every folder was before this.
  def change do
    alter table(:private_folders) do
      add :parent_id, references(:private_folders, type: :binary_id), null: true
    end

    create index(:private_folders, [:parent_id])
  end
end
