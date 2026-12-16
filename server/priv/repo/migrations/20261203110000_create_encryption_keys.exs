defmodule Wx.Repo.Migrations.CreateEncryptionKeys do
  use Ecto.Migration

  # Encrypted lists (docs/security.md). The server stores keys it can't use:
  # public keys, private keys locked with a secret only the person has, and
  # list keys sealed to each member.
  def change do
    create table(:user_keys, primary_key: false) do
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), primary_key: true
      add :public_key, :binary, null: false
      add :scheme, :string, null: false
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create table(:identity_wraps, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      # "passkey" (with the credential id) or "secret" (CLI, agents, tests)
      add :kind, :string, null: false
      add :credential_id, :binary
      add :label, :string
      add :wrapped, :binary, null: false
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create index(:identity_wraps, [:user_id])

    create table(:list_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :list_id, references(:lists, type: :binary_id, on_delete: :delete_all), null: false
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :generation, :integer, null: false
      add :scheme, :string, null: false
      add :sealed, :binary, null: false
      add :sealed_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create unique_index(:list_keys, [:list_id, :user_id, :generation])

    alter table(:lists) do
      add :encrypted, :boolean, null: false, default: false
      add :key_generation, :integer, null: false, default: 0
    end
  end
end
