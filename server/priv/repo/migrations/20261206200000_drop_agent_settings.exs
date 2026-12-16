defmodule Wx.Repo.Migrations.DropAgentSettings do
  use Ecto.Migration

  # The server no longer starts agents with Claude Code routines (a Claude Code
  # session watching with `wx watch` does that job): their fire URLs and tokens go.
  def up do
    drop table(:agent_settings)
  end

  def down do
    create table(:agent_settings, primary_key: false) do
      add :agent_id, references(:users, type: :binary_id), primary_key: true
      add :routine_url, :text
      add :routine_token, :binary
      add :last_fired_at, :utc_datetime_usec
      add :last_error, :text
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end
  end
end
