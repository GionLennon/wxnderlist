defmodule Wx.Repo.Migrations.AddAppleSubToUsers do
  use Ecto.Migration

  def change do
    # Sign in with Apple: Apple's stable user id ("sub") for the account.
    alter table(:users) do
      add :apple_sub, :string
    end

    create unique_index(:users, [:apple_sub])
  end
end
