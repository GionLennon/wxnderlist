defmodule Wx.Repo.Migrations.CreatePushDevices do
  use Ecto.Migration

  # A phone or Mac that can be sent pushes (APNs): its token, which APNs
  # environment and app it came from. It belongs to the sign-in that registered
  # it, so signing out (or revoking that device, or deleting the account) drops it.
  def change do
    create table(:push_devices, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :api_token_id, references(:api_tokens, type: :binary_id, on_delete: :delete_all), null: false
      add :token, :text, null: false
      add :platform, :text, null: false
      add :environment, :text, null: false
      add :bundle_id, :text, null: false
      add :last_seen_at, :utc_datetime_usec, null: false
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create unique_index(:push_devices, [:token])
    create index(:push_devices, [:user_id])
    create unique_index(:push_devices, [:api_token_id])
  end
end
