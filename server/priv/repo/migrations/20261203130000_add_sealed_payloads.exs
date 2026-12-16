defmodule Wx.Repo.Migrations.AddSealedPayloads do
  use Ecto.Migration

  # Encrypted lists (docs/security.md): a row's content, sealed by the client
  # with the list key of `payload_generation`. The server never opens it.
  @tables ~w(lists tasks subtasks notes pages comments files links)a

  def change do
    for table <- @tables do
      alter table(table) do
        add :payload, :binary
        add :payload_generation, :integer
      end
    end
  end
end
