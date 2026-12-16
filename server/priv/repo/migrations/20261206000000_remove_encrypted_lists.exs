defmodule Wx.Repo.Migrations.RemoveEncryptedLists do
  use Ecto.Migration

  # Encrypted lists are gone (the keys, the sealed payloads, the list flags).
  # A list that was encrypted keeps its content only sealed, so dropping the
  # payloads would lose it: if there are any, this stops and says so, and
  # nothing is dropped (decrypt them first, or delete those lists).
  @tables ~w(lists tasks subtasks notes pages comments files links)a

  def up do
    %{rows: [[lists]]} = repo().query!("SELECT count(*) FROM lists WHERE encrypted")

    sealed =
      for t <- @tables,
          do:
            {t, hd(hd(repo().query!("SELECT count(*) FROM #{t} WHERE payload IS NOT NULL").rows))}

    if lists > 0 or Enum.any?(sealed, fn {_t, n} -> n > 0 end) do
      raise "Encrypted data is still here (#{lists} encrypted lists; sealed rows: #{inspect(Enum.filter(sealed, &(elem(&1, 1) > 0)))}). " <>
              "Dropping it would lose that content: deal with those lists first."
    end

    drop table(:list_keys)
    drop table(:identity_wraps)
    drop table(:user_keys)

    alter table(:lists) do
      remove :encrypted
      remove :key_generation
    end

    for table <- @tables do
      alter table(table) do
        remove :payload
        remove :payload_generation
      end
    end
  end

  # The structure only: what was dropped held no content (up checks that).
  def down do
    for table <- @tables do
      alter table(table) do
        add :payload, :binary
        add :payload_generation, :integer
      end
    end

    alter table(:lists) do
      add :encrypted, :boolean, null: false, default: false
      add :key_generation, :integer, null: false, default: 0
    end

    create table(:user_keys, primary_key: false) do
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :public_key, :binary, null: false
      add :scheme, :string, null: false
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create table(:identity_wraps, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :kind, :string, null: false
      add :credential_id, :binary
      add :label, :string
      add :wrapped, :binary, null: false
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create index(:identity_wraps, [:user_id])

    create table(:list_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :list_id, references(:lists, type: :binary_id, on_delete: :delete_all), null: false
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :generation, :integer, null: false
      add :scheme, :string, null: false
      add :sealed, :binary, null: false
      add :sealed_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create unique_index(:list_keys, [:list_id, :user_id, :generation])
  end
end
