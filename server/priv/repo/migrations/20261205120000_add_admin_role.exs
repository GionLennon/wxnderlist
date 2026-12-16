defmodule Wx.Repo.Migrations.AddAdminRole do
  use Ecto.Migration

  # The admin role ("Can edit and invite", Wx.Permissions): lists and shared
  # folders. Editors with can_invite stay editors (they can still invite, as
  # before); they aren't made admins, which would let them remove people too.
  @tables [:list_memberships, :folder_memberships]

  def up do
    for table <- @tables do
      drop constraint(table, :role_is_known)
      create constraint(table, :role_is_known, check: "role IN ('owner', 'admin', 'editor', 'commenter', 'viewer')")
    end
  end

  def down do
    for table <- @tables do
      execute "UPDATE #{table} SET role = 'editor', can_invite = true WHERE role = 'admin'"
      drop constraint(table, :role_is_known)
      create constraint(table, :role_is_known, check: "role IN ('owner', 'editor', 'commenter', 'viewer')")
    end

    execute "UPDATE invite_links SET role = 'editor' WHERE role = 'admin'"
  end
end
