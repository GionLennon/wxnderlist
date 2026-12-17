defmodule Wx.Repo.Migrations.AddAisleToTasks do
  use Ecto.Migration

  # The aisle of a to-do in a shopping list (Wx.Aisles): set when it is made, moved by hand later.
  def change do
    alter table(:tasks) do
      add :aisle, :text
    end
  end
end
