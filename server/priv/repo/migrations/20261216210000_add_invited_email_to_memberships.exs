defmodule Wx.Repo.Migrations.AddInvitedEmailToMemberships do
  use Ecto.Migration

  # The address an invitation was sent to, until it's accepted (Wx.UserEmails.seen_by/2).
  # Nil for invitations from before this.
  def change do
    alter table(:list_memberships) do
      add :invited_email, :string
    end

    alter table(:folder_memberships) do
      add :invited_email, :string
    end
  end
end
