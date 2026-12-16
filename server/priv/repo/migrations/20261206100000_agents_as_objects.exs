defmodule Wx.Repo.Migrations.AgentsAsObjects do
  use Ecto.Migration

  # Agents become the one way an assistant reaches your lists (Settings ▸
  # Agents): each says which assistant it is for (the walkthrough and the
  # runner), and whose work it picks up. Account-level, owner only: not synced.
  # The MCP URLs that acted as the person themselves stop working.
  def up do
    alter table(:users) do
      add :assistant, :string
      add :pickup_from, :string, null: false, default: "owner"
    end

    execute "UPDATE users SET assistant = 'claude' WHERE kind = 'agent' AND name ILIKE 'claude%'"

    execute """
    UPDATE mcp_urls SET revoked_at = now()
    WHERE kind = 'mcp' AND revoked_at IS NULL AND user_id IN (SELECT id FROM users WHERE kind = 'person')
    """
  end

  def down do
    alter table(:users) do
      remove :assistant
      remove :pickup_from
    end
  end
end
