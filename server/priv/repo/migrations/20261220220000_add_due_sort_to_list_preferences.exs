defmodule Wx.Repo.Migrations.AddDueSortToListPreferences do
  use Ecto.Migration

  # Sort By ▸ Due Date (Wx.ListSort).
  def up do
    drop constraint(:list_preferences, :sort_is_known)
    create constraint(:list_preferences, :sort_is_known, check: "sort IN ('shared', 'alpha', 'recent', 'due', 'manual')")
  end

  def down do
    execute "UPDATE list_preferences SET sort = 'shared' WHERE sort = 'due'"
    drop constraint(:list_preferences, :sort_is_known)
    create constraint(:list_preferences, :sort_is_known, check: "sort IN ('shared', 'alpha', 'recent', 'manual')")
  end
end
