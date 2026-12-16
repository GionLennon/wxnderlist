defmodule Wx.Repo.Migrations.CreateUserEmails do
  use Ecto.Migration

  # More emails for one account (Wx.UserEmails). The account's main email stays
  # in users.email; these are the others. Each signs in and finds invitations.
  def change do
    create table(:user_emails, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, :binary_id, null: false
      add :email, :string, null: false
      add :inserted_at, :utc_datetime_usec, null: false
    end

    create unique_index(:user_emails, ["lower(email)"], name: :user_emails_email_index)
    create index(:user_emails, [:user_id])
  end
end
