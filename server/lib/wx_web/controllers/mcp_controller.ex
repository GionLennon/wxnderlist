defmodule WxWeb.MCPController do
  @moduledoc """
  The remote MCP endpoint (Streamable HTTP): POST JSON-RPC messages to `/mcp`
  with `Authorization: Bearer <access token>`. Requests get a JSON response;
  notifications get 202. There's no server-initiated stream, so GET is 405.
  The server keeps no sessions; the only session id it gives out says the
  client draws MCP Apps (`Wx.MCP.Apps`), so DELETE is 405 too.
  """
  use WxWeb, :controller

  alias Wx.MCP.OAuth

  @doc "POST /mcp/<secret>: the secret in the URL is the credential."
  def post_secret(conn, %{"secret" => secret} = params) do
    Wx.Rates.put_client_ip(WxWeb.ClientIP.from_conn(conn))

    if Wx.Agents.legacy_mode() == :off do
      unauthorized(conn)
    else
      legacy(conn, secret, params)
    end
  end

  defp legacy(conn, secret, params) do
    case Wx.McpUrls.lookup(secret) do
      nil ->
        conn
        |> put_status(404)
        |> json(%{
          error: "not_found",
          message: "This link is invalid. Connect with OAuth at #{OAuth.resource()}"
        })

      %{user: user} ->
        respond(conn, Map.get(params, "_json", Map.delete(params, "secret")), user, legacy: true)
    end
  end

  def post(conn, params) do
    Wx.Rates.put_client_ip(WxWeb.ClientIP.from_conn(conn))

    message = Map.get(params, "_json", params)

    case {conn.assigns[:current_user], get_req_header(conn, "authorization")} do
      {%Wx.User{} = user, _} ->
        respond(conn, message, user, [])

      {nil, ["Bearer " <> token]} ->
        case OAuth.resolve(token) do
          {user, g} ->
            needed =
              message
              |> List.wrap()
              |> Enum.flat_map(&Wx.MCP.Scopes.required(&1, user))
              |> Enum.uniq()

            if needed -- g.scopes == [] do
              respond(conn, message, user,
                via: "oauth:" <> g.client_name,
                read_only: "wx:write" not in g.scopes
              )
            else
              scopes = Enum.join(Enum.uniq((g.scopes -- ["offline_access"]) ++ needed), " ")

              conn
              |> put_resp_header(
                "www-authenticate",
                OAuth.challenge(scopes) <> ~s(, error="insufficient_scope")
              )
              |> put_status(403)
              |> json(%{error: "insufficient_scope", scope: scopes})
            end

          nil ->
            unauthorized(conn)
        end

      _ ->
        unauthorized(conn)
    end
  end

  defp unauthorized(conn) do
    conn
    |> put_resp_header("www-authenticate", OAuth.challenge())
    |> put_status(401)
    |> json(%{error: "unauthorized", message: "Connect with OAuth at " <> OAuth.resource()})
  end

  # MCP Apps (Wx.MCP.Apps): a client that draws them gets a session id saying
  # so from initialize, and sends it back on every request.
  defp respond(conn, message, user, opts) do
    opts = Keyword.put(opts, :session, conn |> get_req_header("mcp-session-id") |> List.first())

    case Wx.MCP.Apps.session_id(message) do
      nil -> conn
      session -> put_resp_header(conn, "mcp-session-id", session)
    end
    |> reply(message, user, opts)
  end

  defp reply(conn, batch, user, opts) when is_list(batch) do
    case batch |> Enum.map(&Wx.MCP.handle(&1, user, opts)) |> Enum.reject(&is_nil/1) do
      [] -> send_resp(conn, 202, "")
      replies -> json(conn, replies)
    end
  end

  defp reply(conn, message, user, opts) do
    case Wx.MCP.handle(message, user, opts) do
      nil -> send_resp(conn, 202, "")
      reply -> json(conn, reply)
    end
  end

  def get(conn, _params), do: conn |> put_resp_header("allow", "POST") |> send_resp(405, "")
end
