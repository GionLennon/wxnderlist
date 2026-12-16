defmodule Wx.Repo.Migrations.CreateSignInRequests do
  use Ecto.Migration

  def change do
    # One per "email me a code": a 6-digit code (typed into an app) and a
    # link token (clicked in a browser), both stored hashed.
    create table(:sign_in_requests, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :email, :string, null: false
      add :code_hash, :binary, null: false
      add :link_hash, :binary, null: false
      add :attempts, :integer, null: false, default: 0
      add :expires_at, :utc_datetime_usec, null: false
      add :used_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end

    create index(:sign_in_requests, [:email, :created_at])
    create unique_index(:sign_in_requests, [:link_hash])

    # Tokens are per device: a name to show in a device list, and when it was last used.
    alter table(:api_tokens) do
      add :name, :string
      add :last_used_at, :utc_datetime_usec
    end
  end
end
