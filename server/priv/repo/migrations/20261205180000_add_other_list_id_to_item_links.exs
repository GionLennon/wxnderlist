defmodule Wx.Repo.Migrations.AddOtherListIdToItemLinks do
  use Ecto.Migration

  # An item link may point at an item in another list (one the person who made
  # it could see then). The link still belongs to its own item's list; it also
  # keeps the list the other item was in when it was linked, so a client that
  # can see that list but no longer has the item can say it's gone ("no longer
  # available") rather than "in a list you can't see". Only ids: never a title.
  # No foreign key: a list can be swept while links into it stay.
  def up do
    alter table(:item_links) do
      add :other_list_id, :binary_id
    end

    execute "UPDATE item_links l SET other_list_id = t.list_id FROM tasks t WHERE t.id = l.other_task_id"
  end

  def down do
    alter table(:item_links) do
      remove :other_list_id
    end
  end
end
