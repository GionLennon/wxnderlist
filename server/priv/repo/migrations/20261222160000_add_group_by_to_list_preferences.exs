defmodule Wx.Repo.Migrations.AddGroupByToListPreferences do
  use Ecto.Migration

  # Group By, kept per person and list (Wx.Grouping.choices(nil)); null is the list's default.
  def change do
    alter table(:list_preferences) do
      add :group_by, :text
    end

    create constraint(:list_preferences, :group_by_is_known,
             check: "group_by IN ('none', 'tag', 'date', 'added', 'person', 'agent', 'status')"
           )
  end
end
