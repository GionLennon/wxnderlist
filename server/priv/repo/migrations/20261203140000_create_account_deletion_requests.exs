defmodule Wx.Repo.Migrations.CreateAccountDeletionRequests do
  use Ecto.Migration

  # Codes emailed to confirm deleting an account (Wx.AccountDeletion). Kept apart
  # from sign-in codes so one can never be used as the other.
  def change do
    create table(:account_deletion_requests, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :code_hash, :binary, null: false
      add :attempts, :integer, null: false, default: 0
      add :expires_at, :utc_datetime_usec, null: false
      add :used_at, :utc_datetime_usec
      add :created_at, :utc_datetime_usec, null: false
    end

    create index(:account_deletion_requests, [:user_id, :created_at])
  end
end
