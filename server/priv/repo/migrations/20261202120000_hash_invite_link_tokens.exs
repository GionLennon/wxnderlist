defmodule Wx.Repo.Migrations.HashInviteLinkTokens do
  use Ecto.Migration
  import Ecto.Query

  # Invite link tokens were stored in plain text. Now, like other secrets, a
  # link is looked up by its SHA-256 (token_hash), and kept encrypted
  # (token_secret) only so its owner can copy it again from the Share panel.
  # Existing links keep working: their tokens are hashed and encrypted here.
  def up do
    alter table(:invite_links) do
      add :token_hash, :binary
      add :token_secret, :binary
    end

    flush()

    for {id, token} <- repo().all(from l in "invite_links", select: {l.id, l.token}) do
      repo().update_all(from(l in "invite_links", where: l.id == ^id),
        set: [token_hash: Wx.Secrets.hash(token), token_secret: Wx.Secrets.encrypt(token, "invite link")])
    end

    drop index(:invite_links, [:token])
    alter table(:invite_links) do
      remove :token
      modify :token_hash, :binary, null: false
      modify :token_secret, :binary, null: false
    end

    create unique_index(:invite_links, [:token_hash])
  end

  def down do
    raise Ecto.MigrationError, "invite link tokens can't be put back in plain text"
  end
end
