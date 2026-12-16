defmodule Wx.Repo.Migrations.CreateAgentWork do
  use Ecto.Migration

  # Agents at work. A claim says a runner (the Mac app, a routine, a scheduled
  # task) has started on one piece of an agent's inbox, so no other runner
  # starts it too: one row per agent, to-do and trigger (the assignment or
  # the comment that asked). Server-side, never synced (not user data).
  #
  # agent_settings: how the server itself starts an agent, when it does: a
  # Claude Code routine's fire URL and its token (encrypted; never shown again).
  def change do
    create table(:agent_claims, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :agent_id, references(:users, type: :binary_id), null: false
      add :task_id, references(:tasks, type: :binary_id), null: false
      add :trigger, :text, null: false
      add :runner, :text, null: false
      add :session_url, :text
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create unique_index(:agent_claims, [:agent_id, :task_id, :trigger])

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
