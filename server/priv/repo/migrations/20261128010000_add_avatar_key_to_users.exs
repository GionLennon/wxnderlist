defmodule Wx.Repo.Migrations.AddAvatarKeyToUsers do
  use Ecto.Migration

  def change do
    # The profile picture: an object in storage (avatars/<user id>/<uuid>).
    alter table(:users) do
      add :avatar_key, :string
    end
  end
end
