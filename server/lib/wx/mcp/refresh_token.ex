defmodule Wx.MCP.RefreshToken do
  use Ecto.Schema
  @primary_key {:digest, :binary, autogenerate: false}
  schema "mcp_refresh_tokens" do
    field :grant_id, :binary_id
    field :issued_at, :utc_datetime_usec
    field :used, :boolean, default: false
    field :used_at, :utc_datetime_usec
  end
end
