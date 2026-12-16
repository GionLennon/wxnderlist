defmodule Wx.Repo.Migrations.AddAgents do
  use Ecto.Migration

  def change do
    # Agents are users: "agent" kind, owned by the person who made them. They
    # join lists like anyone (invited with a role), get assigned to-dos, and
    # reply in comments. They can't sign in by email; their owner gives them
    # a token or an MCP URL.
    alter table(:users) do
      add :kind, :string, null: false, default: "person"
      add :owner_id, :binary_id
    end

    create index(:users, [:owner_id])
  end
end
