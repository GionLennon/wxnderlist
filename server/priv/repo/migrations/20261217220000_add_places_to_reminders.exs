defmodule Wx.Repo.Migrations.AddPlacesToReminders do
  use Ecto.Migration

  # A reminder that fires at a place (arriving at or leaving it) instead of at a time: mode "place", with
  # the place's centre, a radius in metres, an optional name and whether it fires on "arrive" or "leave".
  # It has no `remind_at`: the phone watches the place, the server schedules nothing. A to-do can have one
  # place reminder next to its time reminder (one of each, per person).
  def change do
    alter table(:reminders) do
      modify :remind_at, :utc_datetime_usec, null: true, from: {:utc_datetime_usec, null: false}
      add :latitude, :float
      add :longitude, :float
      add :radius, :integer
      add :place_name, :text
      add :place_trigger, :text
    end

    drop constraint(:reminders, :reminders_rule)

    create constraint(:reminders, :reminders_rule,
             check:
               "(mode = 'fixed' AND day_offset IS NULL AND local_time IS NULL AND remind_at IS NOT NULL) OR " <>
                 "(mode = 'relative' AND day_offset BETWEEN -365 AND 365 AND local_time IS NOT NULL AND time_zone IS NOT NULL) OR " <>
                 "(mode = 'place' AND remind_at IS NULL AND day_offset IS NULL AND local_time IS NULL AND " <>
                 "latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180 AND radius BETWEEN 50 AND 5000 AND " <>
                 "place_trigger IN ('arrive', 'leave'))"
           )

    drop unique_index(:reminders, [:user_id, :task_id], where: "deleted_at IS NULL", name: :reminders_live_user_task_index)

    create unique_index(:reminders, [:user_id, :task_id], where: "deleted_at IS NULL AND mode <> 'place'", name: :reminders_live_user_task_index)
    create unique_index(:reminders, [:user_id, :task_id], where: "deleted_at IS NULL AND mode = 'place'", name: :reminders_live_user_task_place_index)
  end
end
