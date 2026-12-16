defmodule Wx.Repo.Migrations.AddMcpOauth do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      add :created_via, :string
      add :completed_via, :string
      add :assigned_via, :string
      add :agent_claimed, :boolean, null: false, default: false
    end

    alter table(:comments) do
      add :created_via, :string
    end

    create table(:mcp_clients, primary_key: false) do
      add :id, :text, primary_key: true
      add :name, :string, null: false
      add :redirects, {:array, :text}, null: false
      add :method, :string, null: false
      add :secret_hash, :binary
      add :expires_at, :utc_datetime_usec
    end

    create table(:mcp_grants, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :owner_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :actor_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :client_id, :text, null: false
      add :client_name, :string, null: false
      add :resource, :text, null: false
      add :scopes, {:array, :string}, null: false
      add :redirect_uri, :text, null: false
      add :challenge, :string, null: false
      add :code_hash, :binary
      add :access_hash, :binary
      add :access_until, :utc_datetime_usec
      add :last_used_at, :utc_datetime_usec
      add :created_at, :utc_datetime_usec, null: false
    end

    create index(:mcp_grants, [:owner_id])
    create index(:mcp_grants, [:actor_id])
    create unique_index(:mcp_grants, [:code_hash])
    create unique_index(:mcp_grants, [:access_hash])

    create table(:mcp_refresh_tokens, primary_key: false) do
      add :digest, :binary, primary_key: true

      add :grant_id, references(:mcp_grants, type: :binary_id, on_delete: :delete_all),
        null: false

      add :issued_at, :utc_datetime_usec, null: false
      add :used, :boolean, null: false, default: false
    end

    create index(:mcp_refresh_tokens, [:grant_id])
  end
end
