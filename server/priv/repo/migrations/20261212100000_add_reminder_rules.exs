defmodule Wx.Repo.Migrations.AddReminderRules do
  use Ecto.Migration

  # What a reminder means, not just when it fires. `remind_at` stays the
  # delivery instant. A "relative" reminder is a day offset from the to-do's
  # due date (0 the due day, -1 the day before…) at a wall-clock time in its
  # owner's zone: it follows the due date and is carried to a repeat's next
  # to-do. A "fixed" one is an instant (and the zone it was chosen in, to
  # advance it by a repeat's interval). Rows from before this are fixed.
  def change do
    alter table(:reminders) do
      add :mode, :text, null: false, default: "fixed"
      add :day_offset, :integer
      add :local_time, :time
      add :time_zone, :text
    end

    create constraint(:reminders, :reminders_rule,
             check:
               "(mode = 'fixed' AND day_offset IS NULL AND local_time IS NULL) OR " <>
                 "(mode = 'relative' AND day_offset BETWEEN -365 AND 365 AND local_time IS NOT NULL AND time_zone IS NOT NULL)"
           )
  end
end
