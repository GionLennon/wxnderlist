defmodule Wx.ListTextTest do
  @moduledoc "A list copied as text, as fixtures/list_as_text.json says (shared with WxCore's Store.listAsText)."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers

  @fixture Path.expand("../../../fixtures/list_as_text.json", __DIR__) |> File.read!() |> Jason.decode!()

  for c <- @fixture["cases"] do
    @case c
    test "fixture: #{c["name"]}" do
      items =
        for i <- @case["items"],
            do: %{title: i["title"], completed: i["completed"], due_date: i["due_date"], starred: i["starred"], checklists: i["checklists"]}

      assert Wx.ListText.format(@case["title"], items, @case["include_completed"]) == @case["text"]
    end
  end

  test "a list from the database: the user's sort, open to-dos, their subtasks" do
    ann = user!("ann")
    list = list!(ann, "Weekend")
    pack = task!(ann, list, "Pack", %{"starred" => true, "due_date" => "2026-12-20"})
    _water = task!(ann, list, "Water the plants")
    done = task!(ann, list, "Book hotel")
    {:ok, _} = Wx.Tasks.update(ann, done.id, %{"revision" => done.revision, "completed" => true})
    for {title, position, done} <- [{"charger", "a1", false}, {"socks", "a0", true}] do
      {:ok, _} = Wx.Api.Router.call("POST", "subtasks", %{"id" => Wx.UUIDv7.generate(), "task_id" => pack.id, "title" => title, "position" => position, "completed" => done}, ann)
    end


    {:ok, _} = Wx.Web.set_sort(ann, list.id, "alpha")

    assert Wx.ListText.for_list(ann, list.id) ==
             "Weekend\n☐ Pack (due 2026-12-20) ★\n    ☑ socks\n    ☐ charger\n☐ Water the plants"

    # Someone else's list: nothing.
    assert Wx.ListText.for_list(user!("eve"), list.id) == ""
  end
end
