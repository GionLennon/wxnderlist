defmodule Wx.Repo.Migrations.AddSecurityEventsAndUrlScopes do
  use Ecto.Migration

  def change do
    # The security log: what happened to an account (sign-ins, devices,
    # secret URLs, agents, exports). Shown to the account's owner.
    create table(:security_events, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, :binary_id, null: false
      add :kind, :string, null: false
      add :detail, :map, null: false, default: %{}
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end

    create index(:security_events, [:user_id, :created_at])

    # Secret URLs can be read-only (MCP) and can expire.
    alter table(:mcp_urls) do
      add :read_only, :boolean, null: false, default: false
      add :expires_at, :utc_datetime_usec
    end
  end
end
