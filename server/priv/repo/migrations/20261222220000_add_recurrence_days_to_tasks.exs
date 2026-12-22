defmodule Wx.Repo.Migrations.AddRecurrenceDaysToTasks do
  use Ecto.Migration

  # The weekdays a weekly repeat falls on (ISO: Monday 1 … Sunday 7); null repeats on the due date's day.
  def change do
    alter table(:tasks) do
      add :recurrence_days, {:array, :smallint}
    end

    create constraint(:tasks, :recurrence_days_are_weekdays,
             check: "recurrence_days IS NULL OR (cardinality(recurrence_days) BETWEEN 1 AND 7 AND recurrence_days <@ ARRAY[1,2,3,4,5,6,7]::smallint[])"
           )
  end
end
