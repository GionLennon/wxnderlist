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

  @doc """
  The Repeat to-do value: Never, Daily, Weekly, Every 2 weeks, Monthly, Yearly, Every n units,
  or with weekdays "Every week on Mon, Thu" (fixtures/when.json repeat_labels).
  """
  def repeat_label(type, n, days)

  def repeat_label("week", n, [_ | _] = days) do
    names = days |> Enum.sort() |> Enum.map_join(", ", &WxWeb.DateText.weekday_short/1)
    if n in [nil, 1], do: gettext("Every week on %{days}", days: names), else: gettext("Every %{count} weeks on %{days}", count: n, days: names)
  end

  def repeat_label(type, n, _days), do: repeat_label(type, n)

  def repeat_label(nil, _), do: gettext("Never")
  def repeat_label("day", n) when n in [nil, 1], do: gettext("Daily")
  def repeat_label("week", n) when n in [nil, 1], do: gettext("Weekly")
  def repeat_label("month", n) when n in [nil, 1], do: gettext("Monthly")
  def repeat_label("year", n) when n in [nil, 1], do: gettext("Yearly")
  def repeat_label("day", n), do: ngettext("Every %{count} day", "Every %{count} days", n)
  def repeat_label("week", n), do: ngettext("Every %{count} week", "Every %{count} weeks", n)
  def repeat_label("month", n), do: ngettext("Every %{count} month", "Every %{count} months", n)
  def repeat_label("year", n), do: ngettext("Every %{count} year", "Every %{count} years", n)

  @doc """
  The Repeat menu's Custom… editor (fixtures/when.json custom_repeat; WxCore's `When.Repeat`).
  A repeat is `%{type, interval, days}`: weekdays ISO, Monday 1.
  """
  def custom_shown?(%{type: nil}), do: false
  def custom_shown?(%{type: type, interval: n, days: days}),
    do: (days || []) != [] or not Enum.any?(repeat_choices(), fn {_, t, i} -> t == type and i == (n || 1) end)

  @doc "What picking Custom… writes: a weekly repeat gets the due date's weekday (today's when undated); Never is every week on it."
  def custom_start(%{days: [_ | _]} = r, _due, _today), do: r
  def custom_start(%{type: type, interval: n}, due, today) do
    type = type || "week"
    %{type: type, interval: n || 1, days: if(type == "week", do: [Date.day_of_week(due || today)])}
  end

  @doc "Another unit, the number kept: weeks get the due date's weekday, other units no days."
  def custom_unit(r, unit, due, today) do
    days = if unit == "week", do: (r.type == "week" && non_empty(r.days)) || [Date.day_of_week(due || today)]
    %{type: unit, interval: r.interval || 1, days: days}
  end

  @doc "A weekday on or off; the last one stays on."
  def custom_toggle(r, day) when day in 1..7 do
    days = r.days || []
    days = cond do
      day in days and length(days) > 1 -> List.delete(days, day)
      day in days -> days
      true -> Enum.sort([day | days])
    end
    %{r | days: days}
  end

  @doc "Every how many: 1 to 99."
  def custom_every(r, n), do: %{r | interval: n |> max(1) |> min(99)}

  defp non_empty([]), do: nil
  defp non_empty(list), do: list

  @doc "\" on Mon, Thu\" for a weekly repeat's weekdays (ISO, Monday 1), \"\" for none."
  def on_days(days) when is_list(days) and days != [],
    do: " on " <> (days |> Enum.sort() |> Enum.map_join(", ", &Enum.at(~w(Mon Tue Wed Thu Fri Sat Sun), &1 - 1)))

  def on_days(_), do: ""

  @weekday_short ~w(Mon Tue Wed Thu Fri Sat Sun)

  @doc """
  A repeat written out, as wx --repeat and the assistants' repeat take it: "day", "week:2",
  "week:mon,thu", "week:2:mon,thu", "none" (Never). {:ok, {type, interval, days}} or :error
  (fixtures/when.json repeat_text).
  """
  def parse_repeat(text) do
    s = text |> String.trim() |> String.downcase()

    if s in ["none", "never"] do
      {:ok, {nil, nil, nil}}
    else
      with [unit | rest] when unit in ~w(day week month year) <- String.split(s, ":"),
           {:ok, n, rest} <- repeat_number(rest),
           {:ok, days} <- repeat_days(unit, rest) do
        {:ok, {unit, n, days}}
      else
        _ -> :error
      end
    end
  end

  defp repeat_number([first | rest] = all) do
    case Integer.parse(first) do
      {n, ""} when n in 1..99 -> {:ok, n, rest}
      {_, ""} -> :error
      _ -> {:ok, 1, all}
    end
  end

  defp repeat_number([]), do: {:ok, 1, []}

  defp repeat_days(_unit, []), do: {:ok, nil}

  defp repeat_days("week", [list]) do
    days =
      list
      |> String.split(",")
      |> Enum.map(&String.trim/1)
      |> Enum.map(fn name ->
        if String.length(name) >= 2,
          do: Enum.find_index(@weekday_short, &String.starts_with?(String.downcase(&1), String.slice(name, 0, 3)))
      end)

    if Enum.all?(days, & &1), do: {:ok, days |> Enum.map(&(&1 + 1)) |> Enum.uniq() |> Enum.sort()}, else: :error
  end

  defp repeat_days(_unit, _), do: :error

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
