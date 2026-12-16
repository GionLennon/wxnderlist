defmodule Wx.Repo.Migrations.AddNetworkToAgentSignIns do
  use Ecto.Migration

  # A keyed hash of the network `wx login --agent` asked from (Wx.AgentSignIn), so the page that
  # allows it can say when that isn't the browser's. Rows go the night after they expire.
  def change do
    alter table(:agent_sign_ins) do
      add :network, :binary
    end
  end
end
