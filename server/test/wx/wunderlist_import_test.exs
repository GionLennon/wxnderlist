defmodule Wx.WunderlistImportTest do
  use Wx.DataCase, async: true

  import Ecto.Query
  import Wx.SyncHelpers
  alias Wx.Api.Router

  @backup Path.expand("../../../fixtures/wunderlist_backup.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "lists, to-dos in Wunderlist's order, stars, dates, repeats, completion, notes with subtasks, future reminders" do
    ann = user!("ann")
    assert {:ok, %{lists: 1, tasks: 5, notes: 1, reminders: 1}} = Router.call("POST", "import/wunderlist", @backup, ann)

    inbox = Wx.Repo.get_by!(Wx.List, created_by_id: ann.id, is_inbox: true)
    assert [%{title: "Call the bank", starred: true, due_date: ~D[2030-05-01]} = bank] = Wx.Web.tasks(ann, {:list, inbox.id})
    assert [%{remind_at: at}] = Wx.Repo.all(from r in Wx.Reminder, where: r.task_id == ^bank.id)
    assert DateTime.to_iso8601(at) =~ "2030-04-30T08:00:00"

    groceries = Wx.Repo.get_by!(Wx.List, created_by_id: ann.id, title: "Groceries")
    open = Wx.Web.tasks(ann, {:list, groceries.id}) |> Enum.reject(& &1.completed)
    assert Enum.map(open, & &1.title) == ["Party supplies", "Milk", "Bread"]
    milk = Enum.find(open, &(&1.title == "Milk"))
    assert milk.recurrence_type == "week" and milk.recurrence_interval == 1
    assert Wx.Repo.get_by!(Wx.Task, list_id: groceries.id, title: "Coffee beans").completed

    party = Enum.find(open, &(&1.title == "Party supplies"))
    # A Wunderlist note is writing on the page (not a note row).
    assert [%{plain_text: "For Saturday"}] = Wx.Repo.all(from p in Wx.Page, where: p.task_id == ^party.id)
    assert [] = Wx.Repo.all(from n in Wx.Note, where: n.task_id == ^party.id)
    # Subtasks come back as subtasks, in Wunderlist's order, ticks kept.
    assert [{"Balloons", true}, {"Candles", false}] =
             Wx.Repo.all(from s in Wx.Subtask, where: s.task_id == ^party.id, order_by: [s.position, s.id], select: {s.title, s.completed})
  end

  test "something that isn't a backup is refused" do
    ann = user!("ann")
    assert {:error, 422, %{message: "That doesn't look like a Wunderlist backup."}} = Router.call("POST", "import/wunderlist", %{"hello" => 1}, ann)
  end
end
