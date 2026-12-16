defmodule Wx.Repo.Migrations.CreateMcpUrls do
  use Ecto.Migration

  def change do
    # Secret URLs for remote MCP: whoever has the URL acts as the user.
    # Only a hash of the secret is stored; the full URL is shown once.
    create table(:mcp_urls, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, :binary_id, null: false
      add :name, :string, null: false
      add :secret_hash, :binary, null: false
      add :last_used_at, :utc_datetime_usec
      add :revoked_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end

    create unique_index(:mcp_urls, [:secret_hash])
    create index(:mcp_urls, [:user_id])
  end
end
