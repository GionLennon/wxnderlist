defmodule Wx.Repo.Migrations.UploadsAndHistoryVia do
  use Ecto.Migration

  def change do
    # What did it for someone ("agent": an assistant on their MCP URL). Null: they did.
    alter table(:history) do
      add :via, :string
    end
  end
end
