defmodule WxWeb.UserSocket do
  @moduledoc """
  The one WebSocket each client keeps open. Authenticated by device token.

  The socket's id names its token (by hash), so revoking a token, signing
  out, or deleting the account disconnects exactly those devices
  (`disconnect_token/1`).
  """

  use Phoenix.Socket

  channel "user:*", WxWeb.UserChannel
  channel "note:*", WxWeb.NoteChannel
  channel "page:*", WxWeb.PageChannel
  channel "list:*", WxWeb.ListChannel

  @impl true
  def connect(%{"token" => token}, socket, connect_info) when is_binary(token) do
    case Wx.Accounts.user_for_token(token) do
      nil ->
        :error

      user ->
        Wx.Accounts.touch_token(token)
        socket = socket |> assign(:user, user) |> assign(:token_id, token_id(token))
        {:ok, assign(socket, :client_ip, WxWeb.ClientIP.from_connect_info(connect_info))}
    end
  end

  def connect(_params, _socket, _connect_info), do: :error

  @impl true
  def id(socket), do: "token_socket:" <> socket.assigns.token_id

  def token_id(token), do: :crypto.hash(:sha256, token) |> Base.url_encode64(padding: false)

  @doc "Closes every socket opened with this token."
  def disconnect_token(token), do: disconnect_token_hash(:crypto.hash(:sha256, token))

  def disconnect_token_hash(hash), do: WxWeb.Endpoint.broadcast("token_socket:" <> Base.url_encode64(hash, padding: false), "disconnect", %{})
end
