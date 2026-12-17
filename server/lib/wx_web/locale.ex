defmodule WxWeb.Locale do
  @moduledoc """
  The language of a page: the person's `language` setting when they chose one (`en` or `de`),
  else the first of the browser's languages (`Accept-Language`) this server has texts for,
  else English. Tests, MCP, emails and the API stay English.
  """
  import Plug.Conn

  @locales ~w(en de)

  def locales, do: @locales

  @doc "The browser's best language among ours from an `Accept-Language` value (\"de-CH,de;q=0.9,en;q=0.8\"), or English."
  def from_header(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(fn part ->
      [tag | params] = part |> String.trim() |> String.split(";")
      q = Enum.find_value(params, 1.0, fn p -> with "q=" <> n <- String.trim(p), {f, _} <- Float.parse(n), do: f, else: (_ -> nil) end)
      {String.downcase(tag) |> String.split("-") |> hd(), q}
    end)
    |> Enum.sort_by(&elem(&1, 1), :desc)
    |> Enum.find_value("en", fn {lang, q} -> q > 0 and lang in @locales && lang end)
  end

  def from_header(_), do: "en"

  @doc "The language for this person: their setting, else the browser's (`browser`, already resolved)."
  def resolve(user, browser) do
    case user && Wx.Web.setting(user, "language", "system") do
      choice when choice in @locales -> choice
      _ -> if browser in @locales, do: browser, else: "en"
    end
  end

  @doc "The language for a chosen value (`system`, `en`, `de`) and the browser's."
  def resolve_choice(choice, browser), do: if(choice in @locales, do: choice, else: if(browser in @locales, do: browser, else: "en"))

  @doc "A plug (after `fetch_user`): sets this request's language and remembers the browser's for the LiveView."
  def call(conn, _opts) do
    browser = conn |> get_req_header("accept-language") |> List.first() |> from_header()
    put(resolve(conn.assigns[:current_user], browser))
    put_session(conn, :browser_locale, browser)
  end

  def init(opts), do: opts

  def put(locale), do: Gettext.put_locale(WxWeb.Gettext, locale)
end
