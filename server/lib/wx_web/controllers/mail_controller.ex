defmodule WxWeb.MailController do
  use WxWeb, :controller

  @max_body 2_000_000

  # POST /mail/<secret>: a raw email (message/rfc822 or text/plain) or a webhook's JSON.
  def create(conn, %{"secret" => secret} = params) do
    case Wx.McpUrls.user_for_secret(secret, "mail") do
      nil ->
        conn |> put_status(404) |> json(%{error: "not_found"})

      user ->
        # Counted like any new to-do from outside (Wx.Rates, per person and network).
        Wx.Rates.put_client_ip(WxWeb.ClientIP.from_conn(conn))
        # JSON and forms are already parsed; a raw email is still in the body.
        type = conn |> get_req_header("content-type") |> List.first("") |> String.downcase()

        {message, conn} =
          if String.contains?(type, ["json", "form"]) do
            {params |> Map.delete("secret") |> Wx.MailIn.parse(), conn}
          else
            # An email's text, not its attachments: 2 MB is plenty (the rest isn't read).
            {_, raw, conn} = Plug.Conn.read_body(conn, length: @max_body, read_length: @max_body)

            case Wx.MailIn.parse(raw) do
              %{subject: "", text: ""} -> {params |> Map.delete("secret") |> Wx.MailIn.parse(), conn}
              message -> {message, conn}
            end
          end

        case Wx.MailIn.add(user, message) do
          {:ok, task} -> json(conn, %{added: %{id: task.id, title: task.title}})
          {:ok, task, :without_text} -> json(conn, %{added: %{id: task.id, title: task.title}, message: "The email's text couldn't be added."})
          {:error, 429, body} -> conn |> put_status(429) |> json(body)
          _ -> conn |> put_status(422) |> json(%{error: "empty", message: "The email had no subject or text."})
        end
    end
  end
end
