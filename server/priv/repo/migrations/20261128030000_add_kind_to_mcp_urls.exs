defmodule Wx.Repo.Migrations.AddKindToMcpUrls do
  use Ecto.Migration

  def change do
    # Secret URLs come in kinds: "mcp" (acts as you) and "calendar" (a
    # read-only feed of your to-dos with due dates). A secret only works for
    # its own kind.
    alter table(:mcp_urls) do
      add :kind, :string, null: false, default: "mcp"
    end
  end
end
