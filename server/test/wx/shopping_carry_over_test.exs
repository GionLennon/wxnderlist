defmodule Wx.ShoppingCarryOverTest do
  @moduledoc "A shopping list's switch and its aisles survive a copy, a backup and a repeat."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    list = list!(ann, "Einkauf")
    {:ok, _} = Router.call("PUT", "lists/#{list.id}", %{"revision" => reload(list).revision, "shopping" => true}, ann)
    list = reload(list)
    t = task!(ann, list, "Dingsbums")
    {:ok, %{object: t}} = Router.call("PUT", "tasks/#{t.id}", %{"revision" => reload(t).revision, "aisle" => "household"}, ann)
    {:ok, ann: ann, list: list, task: t}
  end

  test "duplicating a shopping list keeps the switch and each aisle", c do
    new_id = Wx.UUIDv7.generate()
    {:ok, %{object: copy}} = Router.call("POST", "lists/#{c.list.id}/duplicate", %{"id" => new_id}, c.ann)
    assert copy.shopping
    assert [%{aisle: "household"}] = Wx.Web.tasks(c.ann, {:list, new_id})
  end

  test "a backup restores the switch and the aisles", c do
    backup = Wx.Backup.account(c.ann)
    assert Enum.any?(backup.lists, &(&1.id == c.list.id and &1.shopping))
    assert Enum.any?(backup.tasks, &(&1.id == c.task.id and &1.aisle == "household"))

    other = user!("bea")
    {:ok, zip, []} = Wx.Backup.export(c.ann)
    {:ok, _} = Wx.Backup.restore(other, zip)
    restored = Wx.Backup.account(other)
    assert [%{shopping: true} = list] = Enum.filter(restored.lists, &(&1.title == "Einkauf"))
    assert [%{aisle: "household"}] = Enum.filter(restored.tasks, &(&1.list_id == list.id))
  end

  test "the next to-do of a repeat has the same aisle", c do
    {:ok, %{object: r}} = Router.call("PUT", "tasks/#{c.task.id}", %{"revision" => Wx.Repo.get!(Wx.Task, c.task.id).revision, "recurrence_type" => "week", "recurrence_interval" => 1, "due_date" => "2026-12-20"}, c.ann)
    {:ok, _} = Router.call("PUT", "tasks/#{r.id}", %{"revision" => r.revision, "completed" => true}, c.ann)
    next = Wx.Repo.get!(Wx.Task, Wx.Repo.get!(Wx.Task, r.id).next_occurrence_id)
    assert next.aisle == "household"
  end
end
