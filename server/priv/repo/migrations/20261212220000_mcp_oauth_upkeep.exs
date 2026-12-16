defmodule Wx.Repo.Migrations.McpOauthUpkeep do
  use Ecto.Migration

  def change do
    # When a refresh token was used: a repeat moments later is a retry, not a stolen token.
    alter table(:mcp_refresh_tokens) do
      add :used_at, :utc_datetime_usec
    end

    # Registered apps nobody has connected for a while are deleted.
    alter table(:mcp_clients) do
      add :used_at, :utc_datetime_usec, null: false, default: fragment("now()")
    end

    create index(:mcp_grants, [:client_id])
  end
end
