defmodule Wx.Repo.Migrations.AddShoppingToLists do
  use Ecto.Migration

  # A shopping list: ticked items stay as the list's own catalogue. Typing a name that is
  # already there brings the ticked one back (or points at the open one) instead of adding twice.
  def change do
    alter table(:lists) do
      add :shopping, :boolean, null: false, default: false
    end
  end
end
