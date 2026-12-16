defmodule Wx.Repo.Migrations.CreateAgentSignIns do
  use Ecto.Migration

  # `wx login --agent` waiting for its owner to allow it in a browser (Wx.AgentSignIn).
  def change do
    create table(:agent_sign_ins, primary_key: false) do
      add :id, :binary_id, primary_key: true
      # The hash of the token `wx` made for itself. Allowing it makes that token work.
      add :token_hash, :binary, null: false
      # What both sides show, so a person can check it's the same request.
      add :code, :text, null: false
      add :agent, :text
      add :device, :text, null: false
      add :allowed_id, references(:users, type: :binary_id, on_delete: :delete_all)
      add :denied, :boolean, null: false, default: false
      add :expires_at, :utc_datetime_usec, null: false
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end

    create unique_index(:agent_sign_ins, [:token_hash])
    create unique_index(:agent_sign_ins, [:code])
    create index(:agent_sign_ins, [:expires_at])
  end
end
