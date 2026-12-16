defmodule Wx.MCP.Grant do
  use Ecto.Schema
  @primary_key {:id, :binary_id, autogenerate: false}
  schema "mcp_grants" do
    field :owner_id, :binary_id
    field :actor_id, :binary_id
    field :client_id, :string
    field :client_name, :string
    field :resource, :string
    field :scopes, {:array, :string}
    field :redirect_uri, :string
    field :challenge, :string
    field :pending, :map
    field :code_hash, :binary
    field :access_hash, :binary
    field :access_until, :utc_datetime_usec
    field :last_used_at, :utc_datetime_usec
    field :created_at, :utc_datetime_usec
  end
end
