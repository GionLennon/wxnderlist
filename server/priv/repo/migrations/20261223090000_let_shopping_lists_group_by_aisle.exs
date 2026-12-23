defmodule Wx.Repo.Migrations.LetShoppingListsGroupByAisle do
  use Ecto.Migration

  # Our shopping lists also group by aisle: the check from 20261222160000 didn't know it.
  def up do
    drop constraint(:list_preferences, :group_by_is_known)
    create constraint(:list_preferences, :group_by_is_known, check: "group_by IN ('none', 'tag', 'date', 'added', 'person', 'agent', 'status', 'aisle')")
  end

  def down do
    execute "UPDATE list_preferences SET group_by = NULL WHERE group_by = 'aisle'"
    drop constraint(:list_preferences, :group_by_is_known)
    create constraint(:list_preferences, :group_by_is_known, check: "group_by IN ('none', 'tag', 'date', 'added', 'person', 'agent', 'status')")
  end
end
