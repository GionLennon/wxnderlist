defmodule Wx.McpUrls do
  @moduledoc """
  Secret URLs for remote MCP (`<public url>/mcp/<secret>`). Paste one into
  an assistant and it acts as you (or as the agent the URL belongs to). The
  secret is shown once when created; only its hash is kept. Revoke a URL to
  cut it off.
  """

  import Ecto.Query
  alias Wx.{Repo, User}

  defmodule McpUrl do
    @moduledoc false
    use Ecto.Schema
    @primary_key {:id, :binary_id, autogenerate: false}
    schema "mcp_urls" do
      field :user_id, :binary_id
      field :name, :string
      field :kind, :string, default: "mcp"
      field :secret_hash, :binary
      field :last_used_at, :utc_datetime_usec
      field :revoked_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end
  end

  def url(secret), do: Wx.Emails.url("/mcp/" <> secret)

  @doc "Creates an agent's connector URL. Returns `{:ok, %{id, name, url}}`; the URL can't be shown again."
  def create(%User{kind: "agent"} = user, name) do
    name = String.trim(name || "")

    cond do
      name == "" ->
        {:error, {:invalid, "Give the URL a name (which assistant it's for)."}}

      length(list(user)) >= Wx.Limits.get(:mcp_urls_per_person) ->
        {:error, {:invalid, "You have too many MCP URLs (at most #{Wx.Limits.get(:mcp_urls_per_person)}). Remove one first."}}

      true ->
      secret = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
      row = Repo.insert!(%McpUrl{id: Wx.UUIDv7.generate(), user_id: user.id, name: name, secret_hash: hash(secret)})
      Wx.Security.record(user, :mcp_url_created, name: name)
      {:ok, %{id: row.id, name: row.name, url: url(secret), created_at: row.created_at}}
    end
  end

  @doc "Permanently remove retired MCP digests after the operator has disabled long links."
  def purge_retired_links do
    if Wx.Agents.legacy_mode() == :off do
      {count, _} = Repo.delete_all(where(McpUrl, kind: "mcp"))
      {:ok, count}
    else
      {:error, :still_enabled}
    end
  end

  def list(%User{} = user) do
    McpUrl
    |> where([u], u.user_id == ^user.id and is_nil(u.revoked_at) and u.kind == "mcp")
    |> order_by(:id)
    |> Repo.all()
    |> Enum.map(&%{id: &1.id, name: &1.name, created_at: &1.created_at, last_used_at: &1.last_used_at})
  end

  @doc "The agent an MCP secret acts as, or nil (unknown or replaced)."
  def lookup(secret) when is_binary(secret) do
    now = DateTime.utc_now()

    # Only an agent's URL: one can't act as a person.
    with %McpUrl{} = row <- Repo.one(from u in McpUrl, where: u.secret_hash == ^hash(secret) and is_nil(u.revoked_at) and u.kind == "mcp"),
         %User{deleted_at: nil, kind: "agent"} = user <- Repo.get(User, row.user_id) do
      if is_nil(row.last_used_at), do: Wx.Security.record(row.user_id, :mcp_url_first_used, name: row.name)
      Repo.update_all(where(McpUrl, id: ^row.id), set: [last_used_at: now])
      %{user: user}
    else
      _ -> nil
    end
  end

  @doc "The user a secret belongs to (and marks it used), or nil."
  def user_for_secret(secret, kind) when is_binary(secret) do
    with %McpUrl{} = row <- Repo.one(from u in McpUrl, where: u.secret_hash == ^hash(secret) and is_nil(u.revoked_at) and u.kind == ^kind),
         %User{deleted_at: nil} = user <- Repo.get(User, row.user_id) do
      Repo.update_all(where(McpUrl, id: ^row.id), set: [last_used_at: DateTime.utc_now()])
      user
    else
      _ -> nil
    end
  end

  @doc "A new calendar feed URL (the old one stops working). There's one per account."
  def rotate_calendar(%User{} = user) do
    revoke_calendar(user)
    secret = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    Repo.insert!(%McpUrl{id: Wx.UUIDv7.generate(), user_id: user.id, name: "calendar", kind: "calendar", secret_hash: hash(secret)})
    Wx.Security.record(user, :calendar_url_created)
    {:ok, %{url: Wx.Emails.url("/calendar/#{secret}.ics")}}
  end

  @doc "A new mail-in URL (the old one stops working). There's one per account."
  def rotate_mail(%User{} = user) do
    Repo.update_all(where(McpUrl, [u], u.user_id == ^user.id and u.kind == "mail" and is_nil(u.revoked_at)), set: [revoked_at: DateTime.utc_now()])
    secret = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    Repo.insert!(%McpUrl{id: Wx.UUIDv7.generate(), user_id: user.id, name: "mail", kind: "mail", secret_hash: hash(secret)})
    Wx.Security.record(user, :mail_url_created)
    {:ok, %{url: Wx.Emails.url("/mail/#{secret}")}}
  end

  def revoke_calendar(%User{} = user) do
    {n, _} = Repo.update_all(where(McpUrl, [u], u.user_id == ^user.id and u.kind == "calendar" and is_nil(u.revoked_at)), set: [revoked_at: DateTime.utc_now()])
    if n > 0, do: Wx.Security.record(user, :calendar_url_revoked)
    :ok
  end

  def has_calendar?(%User{} = user),
    do: Repo.exists?(where(McpUrl, [u], u.user_id == ^user.id and u.kind == "calendar" and is_nil(u.revoked_at)))

  defp hash(secret), do: :crypto.hash(:sha256, secret)
end
