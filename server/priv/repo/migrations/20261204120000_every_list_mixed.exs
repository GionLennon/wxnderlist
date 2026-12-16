defmodule Wx.Repo.Migrations.EveryListMixed do
  use Ecto.Migration

  # Every list holds notes, links and files beside to-dos now: there are no
  # "to-dos only" lists. The column stays (always true) because older apps
  # still read it. Revisions aren't bumped: current apps ignore the column.
  def up do
    execute "UPDATE lists SET mixed = true WHERE mixed = false"
  end

  def down, do: :ok
end
