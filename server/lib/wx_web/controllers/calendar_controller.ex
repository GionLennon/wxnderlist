defmodule WxWeb.CalendarController do
  use WxWeb, :controller

  # GET /calendar/<secret>.ics
  def show(conn, %{"secret" => secret}) do
    case Wx.McpUrls.user_for_secret(String.replace_suffix(secret, ".ics", ""), "calendar") do
      nil ->
        conn |> put_status(404) |> text("Not found")

      user ->
        conn
        |> put_resp_content_type("text/calendar")
        |> put_resp_header("cache-control", "private, max-age=900")
        |> send_resp(200, Wx.Calendar.ics(user))
    end
  end
end
