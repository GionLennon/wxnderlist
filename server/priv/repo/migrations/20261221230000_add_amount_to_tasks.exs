defmodule Wx.Repo.Migrations.AddAmountToTasks do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      add_if_not_exists :amount, :string
    end
  end
end
