defmodule Wx.Repo.Migrations.AddPendingMcpConsent do
  use Ecto.Migration

  def change do
    alter table(:mcp_grants) do
      add :pending, :map
    end
  end
end
