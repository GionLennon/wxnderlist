defmodule WxWeb.ClientIP do
  @moduledoc """
  The network a request came from, for guests and rate limits. Only a header the
  server was told to trust (`CLIENT_IP_HEADER`; on Fly: fly-client-ip): anyone can
  send the others. Without one set, the connection's own address.
  """

  @doc "From a Plug connection."
  def from_conn(%Plug.Conn{} = conn) do
    case header() do
      nil -> conn.remote_ip
      name -> parse(List.keyfind(conn.req_headers, name, 0)) || conn.remote_ip
    end
  end

  @doc """
  From a socket's connect_info (`:peer_data` and `:x_headers`). Sockets only see
  headers that start with x-: with a trusted header they can't see (fly-client-ip),
  the address is unknown (nil), never the proxy's, which everyone would share.
  """
  def from_connect_info(info) when is_map(info) do
    case header() do
      nil -> get_in(info, [:peer_data, :address])
      name -> parse(List.keyfind(Map.get(info, :x_headers) || [], name, 0))
    end
  end

  def from_connect_info(_), do: nil

  defp header do
    case Application.get_env(:wxnderlist, :client_ip_header) do
      name when is_binary(name) and name != "" -> String.downcase(name)
      _ -> nil
    end
  end

  defp parse({_, value}) do
    case :inet.parse_address(String.to_charlist(String.trim(value))) do
      {:ok, ip} -> ip
      _ -> nil
    end
  end

  defp parse(_), do: nil
end
