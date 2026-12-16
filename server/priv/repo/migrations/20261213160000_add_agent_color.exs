defmodule Wx.Repo.Migrations.AddAgentColor do
  use Ecto.Migration

  # An agent's colour key (Wx.AgentColors, fixtures/agent-avatar.json): its hexagon's
  # fill for everyone sharing a list with it. Its owner picks it; nil until then (a
  # colour from its id is drawn meanwhile).
  def change do
    alter table(:users) do
      add :agent_color, :string
    end
  end
end
