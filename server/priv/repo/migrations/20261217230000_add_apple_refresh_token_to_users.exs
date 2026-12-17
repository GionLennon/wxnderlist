defmodule Wx.Repo.Migrations.AddAppleRefreshTokenToUsers do
  use Ecto.Migration

  # Apple's refresh token for the Apple ID that signs in to this account (encrypted, Wx.Secrets), and
  # the client it was given to: deleting the account revokes it (Wx.AppleTokens).
  def change do
    alter table(:users) do
      add :apple_refresh_token, :text
      add :apple_client_id, :string
    end
  end
end
