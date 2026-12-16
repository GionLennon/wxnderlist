defmodule Wx.Repo.Migrations.NoteKindIsPage do
  use Ecto.Migration

  # A note item is a page item now: "page" is the kind stored and synced. No
  # revision bumps: every reader (the server, WxCore) reads "note" as a page, and
  # new apps rewrite their own copies the same way. Older apps that know only
  # "note" draw a page item as a to-do. The server still takes "note" from them
  # and stores it as "page" (Wx.Task.changeset).
  def up do
    drop constraint(:tasks, :tasks_kind)
    execute "UPDATE tasks SET kind = 'page' WHERE kind = 'note'"
    create constraint(:tasks, :tasks_kind, check: "kind IN ('todo', 'page', 'link', 'file')")
  end

  def down do
    drop constraint(:tasks, :tasks_kind)
    execute "UPDATE tasks SET kind = 'note' WHERE kind = 'page'"
    create constraint(:tasks, :tasks_kind, check: "kind IN ('todo', 'note', 'link', 'file')")
  end
end
