defmodule Wx.QuickAdd do
  @moduledoc """
  Quick add, the Elixir port of `WxCore.QuickAdd` (the web and remote MCP use
  it). Both must pass `fixtures/quick_add.json`. See the Swift file for the
  phrases understood; the matching rules here mirror it step by step.

  German phrases ("heute", "morgen", "Do 18:30", "5.12.", "jeden Montag") are read here
  only, not in the Swift port. They pass `fixtures/quick_add_de.json`.
  """

  use Gettext, backend: WxWeb.Gettext

  defstruct title: "", due_date: nil, remind_at: nil, recurrence_type: nil, recurrence_interval: nil, recurrence_days: nil, starred: false, tags: []

  @weekdays ~w(sunday monday tuesday wednesday thursday friday saturday)
  @weekday_pattern "(sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(?:day|nesday|sday|urday)?"
  @months ~w(jan feb mar apr may jun jul aug sep oct nov dec)
  @month_pattern "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*"
  @any_weekday "(?:sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(?:day|nesday|sday|urday)?"
  # A weekday before a date ("thu 3 dec", "friday, dec 4") goes with it.
  @weekday_prefix "(?:(?:sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(?:day|nesday|sday|urday)?,?\\s+)?"

  # German: weekday words (full names, and two-letter forms that are only read before a time),
  # months, and the times read next to a day word. Calendar weekday 1 = Sunday, like `weekday/1`.
  @de_weekday_full "montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag"
  @de_weekday_short "mo|di|mi|do|fr|sa|so"
  @de_weekdays %{"so" => 1, "mo" => 2, "di" => 3, "mi" => 4, "do" => 5, "fr" => 6, "sa" => 7}
  @de_time "\\d{1,2}[:.]\\d{2}|\\d{4}|\\d{1,2}\\s*uhr"
  @de_months ~w(jan feb mär apr mai jun jul aug sep okt nov dez)
  @de_month_pattern "(jan|feb|mär|mar|apr|mai|jun|jul|aug|sep|okt|nov|dez)[a-zä]*"

  def hashtags(text) do
    ~r/(?:^|\s)#([\p{L}\p{N}_-]+)/u
    |> Regex.scan(text, capture: :all_but_first)
    |> Enum.map(fn [t] -> String.downcase(t) end)
    |> Enum.uniq()
  end

  @doc """
  `now` is a UTC DateTime; `offset_seconds` how far local time is ahead of UTC.
  `dates: false` reads no dates, times or repeats (their words stay in the title);
  `star: false` leaves a `*` or `!` in it.
  """
  def parse(input, now \\ DateTime.utc_now(), offset_seconds \\ 0, opts \\ []) do
    local_now = DateTime.add(now, offset_seconds) |> DateTime.to_naive()
    today = NaiveDateTime.to_date(local_now)
    state = %{text: " " <> input <> " ", due: nil, time: nil, weekday: false, result: %__MODULE__{title: input}}

    state =
      if Keyword.get(opts, :dates, true) and not unsupported_repeat?(input),
        do: state |> repeats(today) |> dates(today) |> times(),
        else: state

    state = if Keyword.get(opts, :star, true), do: star(state), else: state
    finish(state, input, today, local_now, offset_seconds)
  end

  # Repeats the data can't hold (several weekdays, weekdays only, hours, an end date, "from
  # completion"): read nothing from the whole text, so the words stay as typed and no half of
  # the repeat is set. (Several weekdays are read in English, not yet in German.)
  @unsupported [
    "\\bjede[nrsm]?\\s+(?:\\S+\\s+)?(?:werktag|stunde|minute)",
    "\\balle\\s+\\d+\\s+(?:werktage|stunden|minuten)",
    "\\bjede[nr]\\s+(?:" <> @de_weekday_full <> "|" <> @de_weekday_short <> ")\\.?\\s*(?:,|und)\\s*(?:" <> @de_weekday_full <> "|" <> @de_weekday_short <> ")\\b",
    "\\bjede[nr]\\s+\\d{1,2}\\.\\s*(?:,|und)",
    "\\b(?:jeden|jede|jedes|alle)!",
    "\\b(?:jede[nrs]?|alle|täglich|wöchentlich|monatlich|jährlich)\\b.*\\b(?:bis\\s+(?:zum\\s+)?\\d{1,2}\\.|für\\s+\\d+\\s+(?:tage|wochen|monate|jahre))"
  ]

  defp unsupported_repeat?(input), do: Enum.any?(@unsupported, &Regex.match?(Regex.compile!(&1, "iu"), input))

  @doc """
  A date, time or repeat in `input` for the add fields to offer, never taken on its own:
  `{label, quick}` ("Tomorrow at 5 PM · Weekly"; the dates, and the title with their words
  taken out, a star or tags as typed), or nil (none, or nothing would be left of the title).
  """
  def suggestion(input, now \\ DateTime.utc_now(), offset_seconds \\ 0) do
    quick = parse(input, now, offset_seconds, star: false)

    if (quick.due_date || quick.remind_at || quick.recurrence_type) && quick.title != input |> String.split() |> Enum.join(" "),
      do: {label(quick, now, offset_seconds), quick}
  end

  @doc "Today and Tomorrow for what's typed, to tap when no date is (the words stay): `{label, quick}` each."
  def quick_dates(input, now \\ DateTime.utc_now(), offset_seconds \\ 0) do
    today = now |> DateTime.add(offset_seconds) |> DateTime.to_date()

    for days <- [0, 1] do
      quick = %__MODULE__{title: input, due_date: today |> Date.add(days) |> Date.to_iso8601()}
      {label(quick, now, offset_seconds), quick}
    end
  end

  @doc """
  How an add reads dates: `:read` from its words (MCP, mail-in), or `{:tapped, quick}`
  only from the suggestion tapped in an add field (nil: none was).
  """
  def reading(input, dates, now \\ DateTime.utc_now(), offset_seconds \\ 0)
  def reading(input, :read, now, offset_seconds), do: parse(input, now, offset_seconds)
  def reading(input, {:tapped, accepted}, now, offset_seconds), do: adding(input, accepted, now, offset_seconds)

  @doc "What an add field adds: its words as typed (a star and tags read, no dates), with the tapped suggestion's dates (nil: none)."
  def adding(input, accepted, now \\ DateTime.utc_now(), offset_seconds \\ 0) do
    quick = parse(input, now, offset_seconds, dates: false)

    case accepted do
      nil -> quick
      a -> %{quick | due_date: a.due_date, remind_at: a.remind_at, recurrence_type: a.recurrence_type, recurrence_interval: a.recurrence_interval, recurrence_days: a.recurrence_days}
    end
  end


  @doc """
  The suggestion's words: "Today", "Tomorrow", "Friday" (this week), "Dec 12" (", 2027" in another
  year), "at 5 PM", then " · Daily"… or "Every 2 weeks".
  """
  def label(quick, now \\ DateTime.utc_now(), offset_seconds \\ 0) do
    today = now |> DateTime.add(offset_seconds) |> DateTime.to_date()

    day =
      with d when is_binary(d) <- quick.due_date, {:ok, date} <- Date.from_iso8601(d) do
        case Date.diff(date, today) do
          0 -> gettext("Today")
          1 -> gettext("Tomorrow")
          n when n in 2..6 -> WxWeb.DateText.strftime(date, "%A")
          _ -> if(date.year == today.year, do: WxWeb.DateText.strftime(date, "%b %-d"), else: WxWeb.DateText.strftime(date, "%b %-d, %Y"))
        end
      else
        _ -> nil
      end

    time =
      with at when is_binary(at) <- quick.remind_at, {:ok, utc, _} <- DateTime.from_iso8601(at) do
        local = DateTime.add(utc, offset_seconds)
        if Gettext.get_locale(WxWeb.Gettext) == "de" do
          "#{String.pad_leading("#{local.hour}", 2, "0")}:#{String.pad_leading("#{local.minute}", 2, "0")}"
        else
          h = rem(local.hour, 12)
          h = if h == 0, do: 12, else: h
          clock = if local.minute == 0, do: "#{h}", else: "#{h}:#{String.pad_leading("#{local.minute}", 2, "0")}"
          clock <> if(local.hour < 12, do: " AM", else: " PM")
        end
      else
        _ -> nil
      end

    when_ =
      case {day, time} do
        {nil, nil} -> nil
        {nil, t} -> gettext("At %{time}", time: t)
        {d, nil} -> d
        {d, t} -> gettext("%{day} at %{time}", day: d, time: t)
      end

    every = quick.recurrence_type && Wx.When.repeat_label(quick.recurrence_type, quick.recurrence_interval, quick.recurrence_days)

    [when_, every] |> Enum.reject(&is_nil/1) |> Enum.join(" · ")
  end

  # Removes the first match of `pattern` (case-insensitive) and returns {captures, state}.
  defp take(state, pattern) do
    re = Regex.compile!("(?<=\\s)(?:(?:on|by|due|at|am|um|bis|ab)\\s+)?" <> pattern <> "(?=[\\s,.;]|$)", "iu")

    case Regex.run(re, state.text, return: :index) do
      nil ->
        {nil, state}

      [{start, len} | groups] ->
        captures = Enum.map(groups, fn
          {-1, 0} -> ""
          {s, l} -> state.text |> binary_part(s, l) |> String.downcase()
        end)

        text = binary_part(state.text, 0, start) <> " " <> binary_part(state.text, start + len, byte_size(state.text) - start - len)
        {captures, %{state | text: text}}
    end
  end

  defp de_weekday_number(s), do: Map.fetch!(@de_weekdays, String.slice(s, 0, 2))

  defp de_month_number("mar"), do: 3
  defp de_month_number(m), do: Enum.find_index(@de_months, &(&1 == String.slice(m, 0, 3))) + 1

  defp weekday_number(s), do: Enum.find_index(@weekdays, &String.starts_with?(&1, String.slice(s, 0, 3))) + 1

  # Calendar weekday 1 = Sunday … 7 = Saturday, like Swift's Calendar.
  defp weekday(date), do: rem(Date.day_of_week(date), 7) + 1

  defp next_weekday(today, wd, strictly_after) do
    start = if strictly_after, do: Date.add(today, 1), else: today
    Enum.find(0..7, &(weekday(Date.add(start, &1)) == wd)) |> then(&Date.add(start, &1))
  end

  # "nächsten Freitag", as Todoist reads it (weeks start on Monday): a day still ahead this week
  # means the one of next week; a day already gone this week (or today) means its next turn.
  defp following_weekday(today, wd) do
    iso = if wd == 1, do: 7, else: wd - 1
    this_week = Date.add(today, iso - Date.day_of_week(today))

    if Date.compare(this_week, today) == :gt,
      do: Date.add(this_week, 7),
      else: next_weekday(today, wd, true)
  end

  defp holiday(h) when h in ["silvester"], do: {12, 31}
  defp holiday(h) when h in ["neujahr", "neujahrstag"], do: {1, 1}
  defp holiday("halloween"), do: {10, 31}
  defp holiday(_valentin), do: {2, 14}

  # "6 Wochen vor dem 21. Juli": the first such day that isn't past, this year's or next year's.
  defp around(today, n, unit, dir, month, day) do
    days = if String.starts_with?(unit, "w"), do: 7 * n, else: n
    days = if dir == "vor", do: -days, else: days

    Enum.find_value([today.year, today.year + 1], fn y ->
      d = y |> clamped(month, day) |> Date.add(days)
      if Date.compare(d, today) != :lt, do: d
    end)
  end

  # "dritter Freitag im Januar": the next one that isn't past. `n` is 1..4 or :last.
  defp nth_weekday_upcoming(today, n, wd, month) do
    iso = if wd == 1, do: 7, else: wd - 1

    Enum.find_value([today.year, today.year + 1], fn y ->
      first = Date.new!(y, month, 1)
      last = Date.end_of_month(first)

      d =
        if n == :last,
          do: Date.add(last, -rem(Date.day_of_week(last) - iso + 7, 7)),
          else: Date.add(first, rem(iso - Date.day_of_week(first) + 7, 7) + 7 * (n - 1))

      if Date.compare(d, today) != :lt, do: d
    end)
  end

  defp upcoming(today, month, day) do
    Enum.find_value([today.year, today.year + 1], fn y ->
      case clamped(y, month, day) do
        nil -> nil
        d -> if Date.compare(d, today) != :lt, do: d
      end
    end)
  end

  # "5.12." is the next 5 December, "5.12.2027" that day. An impossible date is no date.
  defp german_date(today, day, month, "") when month in 1..12 and day in 1..31, do: upcoming(today, month, day)
  defp german_date(_today, day, month, year) when month in 1..12 and day in 1..31 and year != "", do: clamped(String.to_integer(year), month, day)
  defp german_date(_today, _day, _month, _year), do: nil

  # A day past the end of its month is the month's last day ("the 31st" in
  # November, "feb 30"); an impossible month is no date (as in Swift).
  defp clamped(year, month, day) when month in 1..12 do
    last = Calendar.ISO.days_in_month(year, month)
    Date.new!(year, month, day |> max(1) |> min(last))
  end

  defp clamped(_year, _month, _day), do: nil

  defp unit("t" <> _), do: "day"
  defp unit("j" <> _), do: "year"
  defp unit("d" <> _), do: "day"
  defp unit("w" <> _), do: "week"
  defp unit("m" <> _), do: "month"
  defp unit(_), do: "year"

  defp put(state, fields), do: %{state | result: struct(state.result, fields)}

  defp repeats(state, today) do
    with {nil, state} <- take(state, "(?:jeden|jeder)\\s+zweiten\\s+(" <> @de_weekday_full <> ")") |> on(fn [wd], s ->
           # Todoist starts with the Friday after the next one, not the next one.
           s |> put(recurrence_type: "week", recurrence_interval: 2) |> Map.put(:due, today |> next_weekday(de_weekday_number(wd), false) |> Date.add(7))
         end),
         {nil, state} <- take(state, "(?:jeden|jede|jedes)\\s+(zweit|dritt|viert)(?:e|en|es)\\s+(tag|woche|monat|jahr)") |> on(fn [n, u], s ->
           put(s, recurrence_type: unit(u), recurrence_interval: %{"zweit" => 2, "dritt" => 3, "viert" => 4}[n])
         end),
         {nil, state} <- take(state, "alle\\s+(zwei|drei|vier|fünf|sechs)\\s+(tage|wochen|monate|jahre)") |> on(fn [n, u], s ->
           put(s, recurrence_type: unit(u), recurrence_interval: %{"zwei" => 2, "drei" => 3, "vier" => 4, "fünf" => 5, "sechs" => 6}[n])
         end),
         {nil, state} <- take(state, "(?:jedes\\s+quartal|vierteljährlich)") |> on(fn _, s ->
           put(s, recurrence_type: "month", recurrence_interval: 3)
         end),
         {nil, state} <- take(state, "(?:jeden|jeder)\\s+(" <> @de_weekday_full <> ")") |> on(fn [wd], s ->
           s |> put(recurrence_type: "week", recurrence_interval: 1) |> Map.put(:due, next_weekday(today, de_weekday_number(wd), false))
         end),
         {nil, state} <- take(state, "alle\\s+(\\d{1,3})\\s+(tage|wochen|monate|jahre)") |> on(fn [n, u], s ->
           put(s, recurrence_type: unit(u), recurrence_interval: max(1, String.to_integer(n)))
         end),
         {nil, state} <- take(state, "(?:jeden|jede|jedes)\\s+(tag|woche|monat|jahr)") |> on(fn [u], s ->
           put(s, recurrence_type: unit(u), recurrence_interval: 1)
         end),
         {nil, state} <- take(state, "(täglich|wöchentlich|monatlich|jährlich)") |> on(fn [w], s ->
           put(s, recurrence_type: unit(w), recurrence_interval: 1)
         end),
         # Several weekdays ("every mon and thu"): a weekly repeat on them, due on the soonest.
         {nil, state} <- take(state, "every\\s+(other\\s+)?(" <> @any_weekday <> "(?:\\s*(?:,\\s*(?:and\\s+|&\\s*)?|and\\s+|&\\s*)" <> @any_weekday <> ")+)") |> on(fn [other, list], s ->
           wds = list |> String.downcase() |> String.split(~r/[^a-z]+/, trim: true) |> Enum.reject(&(&1 == "and")) |> Enum.map(&weekday_number/1) |> Enum.uniq()
           due = wds |> Enum.map(&next_weekday(today, &1, false)) |> Enum.min(Date)
           iso = wds |> Enum.map(&if(&1 == 1, do: 7, else: &1 - 1)) |> Enum.sort()
           s |> put(recurrence_type: "week", recurrence_interval: if(other == "", do: 1, else: 2), recurrence_days: iso) |> Map.put(:due, due)
         end),
         {nil, state} <- take(state, "every\\s+(?:other\\s+)?" <> @weekday_pattern) |> on(fn [wd], s ->
           other = state.result.title |> String.downcase() |> String.contains?("every other")
           s |> put(recurrence_type: "week", recurrence_interval: if(other, do: 2, else: 1)) |> Map.put(:due, next_weekday(today, weekday_number(wd), false))
         end),
         {nil, state} <- take(state, "every\\s+month\\s+on\\s+the\\s+(\\d{1,2})(?:st|nd|rd|th)?") |> on(fn [day], s ->
           day = String.to_integer(day)
           d = clamped(today.year, today.month, day)
           d =
             if Date.compare(d, today) == :lt do
               if today.month == 12, do: clamped(today.year + 1, 1, day), else: clamped(today.year, today.month + 1, day)
             else
               d
             end
           s |> put(recurrence_type: "month", recurrence_interval: 1) |> Map.put(:due, d)
         end),
         {nil, state} <- take(state, "every\\s+(\\d{1,4})\\s+(day|week|month|year)s?") |> on(fn [n, u], s ->
           put(s, recurrence_type: unit(u), recurrence_interval: max(1, String.to_integer(n)))
         end),
         {nil, state} <- take(state, "every\\s+(other\\s+)?(day|week|month|year)") |> on(fn [other, u], s ->
           put(s, recurrence_type: unit(u), recurrence_interval: if(other == "", do: 1, else: 2))
         end),
         {nil, state} <- take(state, "(daily|weekly|monthly|yearly|annually)") |> on(fn [w], s ->
           put(s, recurrence_type: if(w == "annually", do: "year", else: unit(w)), recurrence_interval: 1)
         end) do
      state
    else
      {:done, state} -> state
    end
  end

  # Runs `fun` when a take matched; signals the `with` chain to stop.
  defp on({nil, state}, _fun), do: {nil, state}
  defp on({captures, state}, fun), do: {:done, fun.(captures, state)}

  defp dates(%{due: due} = state, _today) when not is_nil(due), do: state

  defp dates(state, today) do
    with {nil, state} <- take(state, "heute?\\s+abend") |> on(fn _, s -> %{s | due: today, time: {19, 0}} end),
         {nil, state} <- take(state, "(?:heute?|heu)") |> on(fn _, s -> %{s | due: today} end),
         {nil, state} <- take(state, "(?:übermorgen|uebermorgen)") |> on(fn _, s -> %{s | due: Date.add(today, 2)} end),
         {nil, state} <- take(state, "(?:morgen|mor)") |> on(fn _, s -> %{s | due: Date.add(today, 1)} end),
         {nil, state} <- take(state, "(?:nächste|naechste)\\s+woche") |> on(fn _, s -> %{s | due: next_weekday(today, 2, true)} end),
         {nil, state} <- take(state, "in\\s+(\\d+|einem|einer|ein|zwei|drei)\\s+(tag|woche|monat|jahr)(?:e|en|n)?") |> on(fn [n, u], s ->
           n = %{"ein" => 1, "einem" => 1, "einer" => 1, "zwei" => 2, "drei" => 3}[n] || String.to_integer(n)
           due = case unit(u) do
             "day" -> Date.add(today, n)
             "week" -> Date.add(today, 7 * n)
             "month" -> Date.shift(today, month: n)
             "year" -> Date.shift(today, year: n)
           end
           %{s | due: due}
         end),
         {nil, state} <- take(state, "(\\d{1,3})\\s+(tage|tagen|wochen)\\s+(vor|nach)\\s+(?:dem\\s+)?(\\d{1,2})\\.\\s*" <> @de_month_pattern) |> on(fn [n, u, dir, d, m], s ->
           %{s | due: around(today, String.to_integer(n), u, dir, de_month_number(m), String.to_integer(d))}
         end),
         {nil, state} <- take(state, "(\\d{1,3})\\s+(tage|tagen|wochen)\\s+(vor|nach)\\s+(silvester|neujahrstag|neujahr|halloween|valentinstag|valentin)") |> on(fn [n, u, dir, h], s ->
           {month, day} = holiday(h)
           %{s | due: around(today, String.to_integer(n), u, dir, month, day)}
         end),
         {nil, state} <- take(state, "(silvester|neujahrstag|neujahr|halloween|valentinstag|valentin)") |> on(fn [h], s ->
           {month, day} = holiday(h)
           %{s | due: upcoming(today, month, day)}
         end),
         {nil, state} <- take(state, "(erst|zweit|dritt|viert|letzt)(?:e|er|en|em|es)\\s+(" <> @de_weekday_full <> ")\\s+im\\s+" <> @de_month_pattern) |> on(fn [n, wd, m], s ->
           %{s | due: nth_weekday_upcoming(today, %{"erst" => 1, "zweit" => 2, "dritt" => 3, "viert" => 4, "letzt" => :last}[n], de_weekday_number(wd), de_month_number(m))}
         end),
         {nil, state} <- take(state, "(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4})?") |> on(fn [d, m | rest], s ->
           %{s | due: german_date(today, String.to_integer(d), String.to_integer(m), List.first(rest) || "")}
         end),
         {nil, state} <- take(state, "(\\d{1,2})\\.\\s*" <> @de_month_pattern) |> on(fn [d, m], s ->
           %{s | due: german_date(today, String.to_integer(d), de_month_number(m), "")}
         end),
         {nil, state} <- take(state, "((?:nächste|naechste)[nrs]?\\s+)?(" <> @de_weekday_full <> ")") |> on(fn [nxt, wd], s ->
           %{s | due: if(nxt != "", do: following_weekday(today, de_weekday_number(wd)), else: next_weekday(today, de_weekday_number(wd), false)), weekday: nxt == ""}
         end),
         {nil, state} <- take(state, "(" <> @de_weekday_short <> ")\\.?(?=\\s+(?:um\\s+\\d{1,2}(?!\\d)|" <> @de_time <> "))") |> on(fn [wd], s ->
           %{s | due: next_weekday(today, de_weekday_number(wd), false), weekday: true}
         end),
         {nil, state} <- take(state, "today") |> on(fn _, s -> %{s | due: today} end),
         {nil, state} <- take(state, "tonight") |> on(fn _, s -> %{s | due: today, time: {20, 0}} end),
         {nil, state} <- take(state, "tomorrow|tmrw") |> on(fn _, s -> %{s | due: Date.add(today, 1)} end),
         {nil, state} <- take(state, "next\\s+week") |> on(fn _, s -> %{s | due: next_weekday(today, 2, true)} end),
         {nil, state} <- take(state, "in\\s+(\\d+|a|an|one|two|three)\\s+(day|week|month|year)s?") |> on(fn [n, u], s ->
           n = %{"a" => 1, "an" => 1, "one" => 1, "two" => 2, "three" => 3}[n] || String.to_integer(n)
           due = case unit(u) do
             "day" -> Date.add(today, n)
             "week" -> Date.add(today, 7 * n)
             "month" -> Date.shift(today, month: n)
             "year" -> Date.shift(today, year: n)
           end
           %{s | due: due}
         end),
         {nil, state} <- take(state, "(\\d{4})-(\\d{2})-(\\d{2})") |> on(fn [y, m, d], s ->
           %{s | due: clamped(String.to_integer(y), String.to_integer(m), String.to_integer(d))}
         end),
         {nil, state} <- take(state, @weekday_prefix <> @month_pattern <> "\\s+(\\d{1,2})(?:st|nd|rd|th)?") |> on(fn [m, d], s ->
           %{s | due: upcoming(today, Enum.find_index(@months, &(&1 == m)) + 1, String.to_integer(d))}
         end),
         {nil, state} <- take(state, @weekday_prefix <> "(\\d{1,2})(?:st|nd|rd|th)?\\s+" <> @month_pattern) |> on(fn [d, m], s ->
           %{s | due: upcoming(today, Enum.find_index(@months, &(&1 == m)) + 1, String.to_integer(d))}
         end),
         {nil, state} <- take(state, "(next\\s+)?" <> @weekday_pattern) |> on(fn [nxt, wd], s ->
           %{s | due: next_weekday(today, weekday_number(wd), nxt != "")}
         end) do
      state
    else
      {:done, state} -> state
    end
  end

  defp times(%{time: t} = state) when not is_nil(t), do: state

  defp times(state) do
    with {nil, state} <- take(state, "(?:noon|mittags?)") |> on(fn _, s -> %{s | time: {12, 0}} end),
         {nil, state} <- take(state, "(morgens|früh|abends?|nachts?|in\\s+der\\s+nacht)") |> on(fn [w], s ->
           %{s | time: if(String.starts_with?(w, "abend"), do: {19, 0}, else: if(w in ["morgens", "früh"], do: {9, 0}, else: {22, 0}))}
         end),
         {nil, state} <- take(state, "(\\d{1,2})\\s*uhr(?:\\s*(\\d{2}))?") |> on(fn [h | rest], s ->
           # A group at the end that didn't match isn't in the list at all.
           m = if rest in [[], [""]], do: 0, else: String.to_integer(hd(rest))
           %{s | time: {String.to_integer(h), m}}
         end),
         {nil, state} <- take_clock(state, "um\\s+(\\d{1,2})[:.](\\d{2})") |> on(fn [h, m], s ->
           %{s | time: {String.to_integer(h), String.to_integer(m)}}
         end),
         {nil, state} <- take_hour(state, "um\\s+(\\d{1,2})(?![\\d:.])") |> on(fn [h], s -> %{s | time: {String.to_integer(h), 0}} end),
         # "12:34" is a time even on its own (a colon, hours under 24, minutes under 60), as is "17.30 Uhr";
         # "17.30" and "1700" alone could be anything, so those wait for a day.
         {nil, state} <- take_clock(state, "(\\d{1,2}):(\\d{2})(?:\\s*uhr)?") |> on(fn [h, m], s ->
           %{s | time: {String.to_integer(h), String.to_integer(m)}}
         end),
         {nil, state} <- take_clock(state, "(\\d{1,2})\\.(\\d{2})\\s*uhr") |> on(fn [h, m], s ->
           %{s | time: {String.to_integer(h), String.to_integer(m)}}
         end),
         {nil, state} <- take_day_time(state, "(\\d{1,2})[:.](\\d{2})") |> on(fn [h, m], s ->
           %{s | time: {String.to_integer(h), String.to_integer(m)}}
         end),
         {nil, state} <- take_day_time(state, "(\\d{2})(\\d{2})") |> on(fn [h, m], s ->
           %{s | time: {String.to_integer(h), String.to_integer(m)}}
         end),
         {nil, state} <- take(state, "(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)") |> on(fn [h, m, ampm], s ->
           h = rem(String.to_integer(h), 12) + if(ampm == "pm", do: 12, else: 0)
           %{s | time: {h, if(m == "", do: 0, else: String.to_integer(m))}}
         end),
         {nil, state} <- take(state, "at\\s+(\\d{1,2}):(\\d{2})") |> on(fn [h, m], s ->
           %{s | time: {String.to_integer(h), String.to_integer(m)}}
         end) do
      state
    else
      {:done, state} -> state
    end
  end

  # A bare time ("17:30", "1700") is only read when a day was, so "Rechnung 1500" stays a title.
  defp take_day_time(%{due: nil} = state, _pattern), do: {nil, state}

  defp take_day_time(state, pattern), do: take_clock(state, pattern)

  # "um 10": an hour on its own, only after "um", and under 24.
  defp take_hour(state, pattern) do
    case take(state, pattern) do
      {[h] = captures, taken} -> if String.to_integer(h) < 24, do: {captures, taken}, else: {nil, state}
      other -> other
    end
  end

  # A time that is one: hours under 24, minutes under 60.
  defp take_clock(state, pattern) do
    case take(state, pattern) do
      {[h, m] = captures, taken} ->
        if String.to_integer(h) < 24 and String.to_integer(m) < 60, do: {captures, taken}, else: {nil, state}

      other ->
        other
    end
  end

  defp star(state) do
    case take(state, "[*!]") do
      {nil, state} -> state
      {_, state} -> put(state, starred: true)
    end
  end

  defp finish(state, input, today, local_now, offset) do
    state =
      case state.time do
        {h, m} when h < 24 and m < 60 ->
          day = state.due || today
          at = NaiveDateTime.new!(day, Time.new!(h, m, 0))
          past = NaiveDateTime.compare(at, local_now) != :gt
          at = if is_nil(state.due) and past, do: NaiveDateTime.add(at, 86_400), else: at
          # A weekday named for today whose time has gone is next week's.
          at = if state.weekday and state.due == today and past, do: NaiveDateTime.add(at, 7 * 86_400), else: at
          utc = at |> DateTime.from_naive!("Etc/UTC") |> DateTime.add(-offset)
          %{state | due: NaiveDateTime.to_date(at)} |> put(remind_at: DateTime.to_iso8601(utc))

        _ ->
          state
      end

    title =
      state.text
      |> String.split()
      |> Enum.join(" ")
      |> String.trim(" ,;")

    title = if title == "", do: String.trim(input), else: title
    result = struct(state.result, title: title, tags: hashtags(title), due_date: state.due && Date.to_iso8601(state.due))
    result
  end
end
