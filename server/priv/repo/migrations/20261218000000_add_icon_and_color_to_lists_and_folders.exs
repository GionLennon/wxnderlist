defmodule Wx.Repo.Migrations.AddIconAndColorToListsAndFolders do
  use Ecto.Migration

  # What a list or folder looks like in the sidebar: an icon (a name from
  # fixtures/list-icons.json) and a colour (a key from it). Nil until someone picks one.
  # (add_if_not_exists: this migration had the version of another one, so a database may have the columns already.)
  def change do
    for table <- [:lists, :private_folders, :shared_folders] do
      alter table(table) do
        add_if_not_exists :icon, :string
        add_if_not_exists :color, :string
      end
    end
  end
end
