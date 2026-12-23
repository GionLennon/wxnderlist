defmodule WxWeb.DateText do
  @moduledoc """
  Days and months in words, in the page's language (`WxWeb.Locale`). Written like
  `Calendar.strftime/3`, with the English patterns the web uses ("%b %-d"); in German
  the order and the names change ("18. Dez").
  """

  @months ~w(Januar Februar März April Mai Juni Juli August September Oktober November Dezember)
  @months_short ~w(Jan Feb Mär Apr Mai Jun Jul Aug Sep Okt Nov Dez)
  @days ~w(Montag Dienstag Mittwoch Donnerstag Freitag Samstag Sonntag)
  @days_short ~w(Mo Di Mi Do Fr Sa So)

  # The English pattern, and how German writes it.
  @german %{
    "%b %-d" => "%-d. %b",
    "%a %b %-d" => "%a, %-d. %b",
    "%a, %b %-d" => "%a, %-d. %b",
    "%A, %B %-d" => "%A, %-d. %B",
    "%b %-d, %Y" => "%-d. %b %Y",
    "%A, %B %-d, %Y" => "%A, %-d. %B %Y",
    "%b %d, %H:%M UTC" => "%d. %b, %H:%M UTC"
  }

  def strftime(date, pattern) do
    case Gettext.get_locale(WxWeb.Gettext) do
      "de" ->
        Calendar.strftime(date, Map.get(@german, pattern, pattern),
          month_names: &Enum.at(@months, &1 - 1),
          abbreviated_month_names: &Enum.at(@months_short, &1 - 1),
          day_of_week_names: &Enum.at(@days, &1 - 1),
          abbreviated_day_of_week_names: &Enum.at(@days_short, &1 - 1)
        )

      _ ->
        Calendar.strftime(date, pattern)
    end
  end

  @doc "The weekday's name, 1 (Monday) to 7."
  def weekday(n), do: strftime(Date.add(~D[2024-01-01], n - 1), "%A")

  @doc "The weekday's short name, 1 (Monday) to 7."
  def weekday_short(n), do: strftime(Date.add(~D[2024-01-01], n - 1), "%a")
end
