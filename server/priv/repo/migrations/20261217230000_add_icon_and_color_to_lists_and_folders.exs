defmodule Wx.Repo.Migrations.AddIconAndColorToListsAndFolders do
  use Ecto.Migration

  # What a list or folder looks like in the sidebar: an icon (a name from
  # fixtures/list-icons.json) and a colour (a key from it). Nil until someone picks one.
  def change do
    for table <- [:lists, :private_folders, :shared_folders] do
      alter table(table) do
        add :icon, :string
        add :color, :string
      end
    end
  end
end
