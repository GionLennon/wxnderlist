defmodule Wx.PlaceReminderTest do
  @moduledoc "Reminders at a place: arriving at or leaving a circle, kept by the server, watched by the phone."
  use Wx.DataCase, async: true
  use Oban.Testing, repo: Wx.Repo

  import Wx.SyncHelpers
  alias Wx.{Reminders, UserItems, UUIDv7}

  @place %{"mode" => "place", "latitude" => 47.3769, "longitude" => 8.5417, "radius" => 150, "place_name" => "Migros", "place_trigger" => "arrive"}

  defp setup_task do
    ann = user!("ann")
    {ann, task!(ann, list!(ann, "Einkauf"), "Milch")}
  end

  defp create(user, task, attrs), do: UserItems.create(user, :reminder, Map.merge(%{"id" => UUIDv7.generate(), "task_id" => task.id}, attrs))

  test "a place reminder is kept as it is and schedules nothing" do
    {ann, task} = setup_task()
    {:ok, %{value: r}} = create(ann, task, @place)
    assert r.mode == "place" and r.remind_at == nil
    assert {r.latitude, r.longitude, r.radius, r.place_name, r.place_trigger} == {47.3769, 8.5417, 150, "Migros", "arrive"}
    refute_enqueued(worker: Reminders.Job)
    assert %{"mode" => "place", "remind_at" => nil, "radius" => 150, "place_trigger" => "arrive"} = Wx.Api.Json.encode(r) |> Jason.encode!() |> Jason.decode!()
  end

  test "the place must be a real one: centre on the map, 50 m to 5 km, arrive or leave" do
    {ann, task} = setup_task()
    bad = fn changes -> assert {:error, _} = create(ann, task, Map.merge(@place, changes)) end
    bad.(%{"latitude" => 91})
    bad.(%{"longitude" => -181})
    bad.(%{"radius" => 10})
    bad.(%{"radius" => 6000})
    bad.(%{"place_trigger" => "sometimes"})
    bad.(%{"latitude" => nil})
    bad.(%{"place_name" => String.duplicate("x", 121)})
  end

  test "a to-do has one reminder by time and one by place, per person" do
    {ann, task} = setup_task()
    at = DateTime.utc_now() |> DateTime.add(3600) |> DateTime.to_iso8601()
    assert {:ok, _} = create(ann, task, %{"remind_at" => at})
    assert {:ok, %{value: place}} = create(ann, task, @place)
    assert {:error, _} = create(ann, task, Map.put(@place, "place_trigger", "leave"))
    assert {:error, _} = create(ann, task, %{"remind_at" => at})
    # The person's own: someone else on the list has theirs.
    # Moving the place keeps it a place.
    {:ok, %{value: moved}} = UserItems.update(ann, :reminder, place.id, %{"revision" => place.revision, "radius" => 300, "place_trigger" => "leave"})
    assert moved.mode == "place" and moved.radius == 300 and moved.place_trigger == "leave" and moved.remind_at == nil
  end

  test "a time reminder carries no place, and the web sees only the time one" do
    {ann, task} = setup_task()
    at = DateTime.utc_now() |> DateTime.add(3600) |> DateTime.to_iso8601()
    {:ok, %{value: timed}} = create(ann, task, Map.merge(%{"remind_at" => at}, %{"latitude" => 1.0, "radius" => 100}))
    assert timed.latitude == nil and timed.radius == nil
    {:ok, _} = create(ann, task, @place)
    assert %{reminder: %Wx.Reminder{mode: "fixed"}} = Wx.Web.task_detail(ann, task.id)
  end

  test "completing a repeating to-do puts the place on the next one" do
    ann = user!("ann")
    task = task!(ann, list!(ann, "Chores"), "Brot kaufen", %{"due_date" => "2026-11-30", "recurrence_type" => "week", "recurrence_interval" => 1})
    {:ok, _} = create(ann, task, @place)
    {:ok, %{changes: changes}} = Wx.Tasks.update(ann, task.id, %{"revision" => task.revision, "completed" => true})
    next = Enum.find(changes, &match?(%Wx.Task{completed: false}, &1))
    # Private to the person, so not in the shared result.
    refute Enum.any?(changes, &match?(%Wx.Reminder{}, &1))
    assert [%Wx.Reminder{mode: "place", place_name: "Migros", radius: 150, remind_at: nil}] = Wx.Reminder |> Ecto.Query.where(task_id: ^next.id) |> Wx.Repo.all()
  end

  test "a backup brings the place back, on the restored to-do" do
    {ann, task} = setup_task()
    {:ok, %{value: r}} = create(ann, task, @place)
    assert Enum.any?(Wx.Backup.account(ann).reminders, &(&1.id == r.id and &1.mode == "place" and &1.radius == 150))

    other = user!("bea")
    {:ok, zip, []} = Wx.Backup.export(ann)
    {:ok, _} = Wx.Backup.restore(other, zip)
    assert [%{mode: "place", place_name: "Migros", place_trigger: "arrive", remind_at: nil}] = Wx.Backup.account(other).reminders
  end
end
