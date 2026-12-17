defmodule Wx.Repo.Migrations.AddDeviceIdToApiTokens do
  use Ecto.Migration

  # The random id an app or browser keeps, so signing in there again replaces its last sign-in
  # (Wx.Accounts.put_device/2). Nil for sign-ins from before this, and from `wx` and agents.
  def change do
    alter table(:api_tokens) do
      add :device_id, :uuid
    end

    create unique_index(:api_tokens, [:user_id, :device_id], where: "device_id IS NOT NULL")
  end
end
