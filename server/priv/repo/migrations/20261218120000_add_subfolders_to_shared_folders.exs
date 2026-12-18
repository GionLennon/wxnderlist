defmodule Wx.Repo.Migrations.AddSubfoldersToSharedFolders do
  use Ecto.Migration

  # The folders inside a shared folder, in order, on the folder's own row (Wx.SubFolders), and which
  # of them a list sits in. They group lists and grant nothing: access stays with the shared folder.
  def change do
    alter table(:shared_folders) do
      add_if_not_exists :subfolders, {:array, :map}, null: false, default: []
    end

    alter table(:lists) do
      add_if_not_exists :subfolder_id, :binary_id
    end
  end
end
