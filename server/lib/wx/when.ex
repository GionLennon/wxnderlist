defmodule Wx.When do
  @moduledoc """
  The When editor's rules, the same as WxCore's `When` (fixtures/when.json):
  the Today, Tomorrow and Next week shortcuts, a month's calendar for the
  account's first weekday, and the words for a reminder ("1 day before at
  18:00", "Every Sunday at 18:00"). Dates here are local calendar days.
  """

  use Gettext, backend: WxWeb.Gettext

  @doc "Today, Tomorrow and Next week (the next Monday strictly after today) for a local `today`."
  def shortcuts(%Date{} = today) do
    to_monday = 8 - Date.day_of_week(today)
    %{today: today, tomorrow: Date.add(today, 1), next_week: Date.add(today, to_monday)}
  end

  @first %{"monday" => 1, "sunday" => 7, "saturday" => 6}

  @doc "The first day a month's calendar shows, for a `start_week` setting (monday, sunday, saturday)."
  def first_shown(%Date{} = month, start_week) do
    first = Date.beginning_of_month(month)
    lead = Integer.mod(Date.day_of_week(first) - Map.get(@first, start_week, 1), 7)
    Date.add(first, -lead)
  end

  @doc "The month's calendar: weeks of seven days (four to six), from `first_shown/2`."
  def weeks(%Date{} = month, start_week) do
    start = first_shown(month, start_week)
    last = Date.end_of_month(month)
    count = div(Date.diff(last, start) + 7, 7)
    for w <- 0..(count - 1), do: for(d <- 0..6, do: Date.add(start, w * 7 + d))
  end

  @doc "Weekday initials' order for a `start_week` setting: 1 Monday … 7 Sunday."
  def weekday_order(start_week) do
    first = Map.get(@first, start_week, 1)
    for i <- 0..6, do: Integer.mod(first - 1 + i, 7) + 1
  end


  @doc """
  The collapsed Remind me value. `reminder` is nil (Off) or a map with
  `mode`, `local_time` (a Time or "HH:MM") and either `day_offset` (relative)
  or `local_date` (fixed, the day in the owner's zone). `due` the to-do's due
  date, `type`/`interval` its repeat, `today` the viewer's local day.
  """
  def summary(nil, _due, _type, _interval, _today), do: gettext("Off")

  def summary(%{mode: "relative", day_offset: offset} = r, due, type, interval, _today) do
    time = hhmm(r.local_time)

    if weekly?(type, interval) and due,
      do: gettext("Every %{weekday} at %{time}", weekday: weekday(Date.add(due, offset)), time: time),
      else: gettext("%{when} at %{time}", when: offset_words(offset), time: time)
  end

  def summary(%{mode: "fixed", local_date: date} = r, _due, type, interval, today) do
    time = hhmm(r.local_time)
    if weekly?(type, interval), do: gettext("Every %{weekday} at %{time}", weekday: weekday(date), time: time), else: gettext("%{when} at %{time}", when: short_date(date, today), time: time)
  end

  @doc "The relative choice's words: Same day, 1 day before, 2 days before, 1 week before, n days before/after."
  def offset_words(0), do: gettext("Same day")
  def offset_words(-1), do: gettext("1 day before")
  def offset_words(-7), do: gettext("1 week before")
  def offset_words(n) when n < 0, do: gettext("%{n} days before", n: -n)
  def offset_words(1), do: gettext("1 day after")
  def offset_words(n), do: gettext("%{n} days after", n: n)

  @doc "Mon, Dec 14 (with the year when it isn't `today`'s)."
  def short_date(%Date{} = date, %Date{} = today) do
    base = WxWeb.DateText.strftime(date, "%a, %b %-d")
    if date.year == today.year, do: base, else: "#{base}, #{date.year}"
  end

  @doc "The editor's heading: When (Reminder when there's a reminder but no due date), Due Today, or Due Mon, Dec 14."
  def heading(due, today, reminder? \\ false)
  def heading(nil, _today, reminder?), do: if(reminder?, do: gettext("Reminder"), else: gettext("When"))
  def heading(%Date{} = due, %Date{} = today, _) when due == today, do: gettext("Due Today")
  def heading(%Date{} = due, today, _), do: gettext("Due %{date}", date: short_date(due, today))

  @doc "The Repeat to-do value: Never, Daily, Weekly, Every 2 weeks, Monthly, Yearly, or Every n units."
  def repeat_label(nil, _), do: gettext("Never")
  def repeat_label("day", n) when n in [nil, 1], do: gettext("Daily")
  def repeat_label("week", n) when n in [nil, 1], do: gettext("Weekly")
  def repeat_label("month", n) when n in [nil, 1], do: gettext("Monthly")
  def repeat_label("year", n) when n in [nil, 1], do: gettext("Yearly")
  def repeat_label("day", n), do: ngettext("Every %{count} day", "Every %{count} days", n)
  def repeat_label("week", n), do: ngettext("Every %{count} week", "Every %{count} weeks", n)
  def repeat_label("month", n), do: ngettext("Every %{count} month", "Every %{count} months", n)
  def repeat_label("year", n), do: ngettext("Every %{count} year", "Every %{count} years", n)

  @doc "The choices Repeat to-do offers, as {label, type, interval}."
  def repeat_choices,
    do: [{gettext("Never"), nil, nil}, {gettext("Daily"), "day", 1}, {gettext("Weekly"), "week", 1}, {gettext("Every 2 weeks"), "week", 2}, {gettext("Monthly"), "month", 1}, {gettext("Yearly"), "year", 1}]

  @doc "The relative choices Remind me offers for a dated to-do, as {label, day_offset}."
  def offset_choices, do: [{gettext("Same day"), 0}, {gettext("1 day before"), -1}, {gettext("2 days before"), -2}, {gettext("1 week before"), -7}]

  @doc """
  The reminder Remind me's switch makes (fixtures/when.json switch_on): a
  future due date, on due date at 09:00; due today, 09:00 or the next whole
  hour, until 22:00; otherwise (no due date, overdue, late) tomorrow at
  09:00, fixed. `now` is the viewer's local time.
  """
  def switch_on(due, %Date{} = today, %Time{} = now) do
    cond do
      due && Date.compare(due, today) == :gt -> %{mode: "relative", day_offset: 0, local_time: ~T[09:00:00]}
      due == today and Time.compare(now, ~T[09:00:00]) == :lt -> %{mode: "relative", day_offset: 0, local_time: ~T[09:00:00]}
      due == today and now.hour < 22 -> %{mode: "relative", day_offset: 0, local_time: Time.new!(now.hour + 1, 0, 0)}
      true -> %{mode: "fixed", local_date: Date.add(today, 1), local_time: ~T[09:00:00]}
    end
  end

  defp weekly?(type, interval), do: type == "week" and interval in [nil, 1]
  defp weekday(%Date{} = date), do: WxWeb.DateText.strftime(date, "%A")
  defp hhmm(%Time{} = t), do: t |> Time.to_iso8601() |> String.slice(0, 5)
  defp hhmm(s) when is_binary(s), do: String.slice(s, 0, 5)
end
