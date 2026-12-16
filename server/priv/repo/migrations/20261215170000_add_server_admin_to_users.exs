defmodule Wx.Repo.Migrations.AddServerAdminToUsers do
  use Ecto.Migration

  # Who may manage people on a self-hosted server (Wx.People). Nothing reads it elsewhere.
  def change do
    alter table(:users) do
      add :server_admin, :boolean, null: false, default: false
    end
  end
end
