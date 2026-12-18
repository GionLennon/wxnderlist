defmodule Wx.Security do
  @moduledoc """
  The security log and devices.

  - The log records what happened to an account: sign-ins (with the device),
    sign-outs, revoked devices, secret URLs created, first used or revoked,
    agents, exports. Only the account's owner sees it.
  - Devices are the account's tokens (one per signed-in app or CLI profile).
    A token that hasn't been used for 90 days stops working; any device can
    be revoked from Settings.
  """

  use Gettext, backend: WxWeb.Gettext

  import Ecto.Query
  alias Wx.{ApiToken, Repo, User}

  @idle_days 90

  def idle_days, do: @idle_days

  defmodule Event do
    @moduledoc false
    use Ecto.Schema
    @primary_key {:id, :binary_id, autogenerate: false}
    schema "security_events" do
      field :user_id, :binary_id
      field :kind, :string
      field :detail, :map, default: %{}
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end
  end

  @doc "Records an event for a user (or a user id)."
  def record(user, kind, detail \\ %{})
  def record(%User{id: id}, kind, detail), do: record(id, kind, detail)

  def record(user_id, kind, detail) when is_binary(user_id) do
    Repo.insert!(%Event{id: Wx.UUIDv7.generate(), user_id: user_id, kind: to_string(kind), detail: Map.new(detail, fn {k, v} -> {to_string(k), v} end)})
    # Devices, URLs and agents show in open Settings pages: tell them (after the
    # write, which callers make before recording it).
    Wx.Api.Broadcast.user_changed(user_id)
    Wx.People.changed()
    :ok
  end

  def record(_, _, _), do: :ok

  @doc "The most recent events, newest first."
  def events(%User{id: id}, limit \\ 200) do
    Event |> where(user_id: ^id) |> order_by(desc: :created_at, desc: :id) |> limit(^limit) |> Repo.all()
  end

  @doc "For someone an admin added who hasn't signed in yet, what was noted when they were (`guessed`: their name is a guess); else nil."
  def first_sign_in(%User{id: id}) do
    events = from(e in Event, where: e.user_id == ^id)

    with %Event{detail: detail} <- Repo.one(from e in events, where: e.kind == "added_to_server", limit: 1),
         false <- Repo.exists?(from e in events, where: e.kind == "signed_in"),
         do: Map.put_new(detail, "guessed", false),
         else: (_ -> nil)
  end

  @doc "What an event says, in words."
  def describe(%Event{kind: kind, detail: d}) do
    device = d["device"] || gettext("a device")

    case kind do
      # A browser's name has its own "on": "Safari on iPhone".
      "signed_in" ->
        (if WxWeb.Browser.name?(device), do: gettext("Signed in with %{device}", device: device), else: gettext("Signed in on %{device}", device: device)) <>
          if(d["method"] in [nil, "email"], do: "", else: ", " <> gettext("with %{method}", method: String.capitalize(d["method"])))
      "account_kept" -> gettext("Added an email to this account")
      "signed_out" -> if(WxWeb.Browser.name?(device), do: gettext("Signed out in %{device}", device: device), else: gettext("Signed out on %{device}", device: device))
      "device_revoked" -> gettext("Signed out %{device} from another device", device: device)
      "mcp_url_created" -> gettext("Made a connector URL for “%{name}”", name: d["name"])
      "agent_connector" -> gettext("Made a new connector URL for “%{name}”", name: d["name"])
      "mcp_url_first_used" -> gettext("The MCP URL for “%{name}” was used for the first time", name: d["name"])
      "mcp_url_revoked" -> gettext("Revoked the MCP URL for “%{name}”", name: d["name"])
      "calendar_url_created" -> gettext("Made a new calendar feed URL")
      "calendar_url_revoked" -> gettext("Turned off the calendar feed")
      "mail_url_created" -> gettext("Made a new mail-in URL")
      "agent_created" -> gettext("Made the agent “%{name}”", name: d["name"])
      "agent_signed_in" -> gettext("Signed %{device} in as the agent “%{agent}”", device: d["device"], agent: d["name"])
      "agent_signed_out" -> gettext("Signed %{device} out of the agent “%{agent}”", device: d["device"], agent: d["name"])
      "agent_token" -> gettext("Made a new token for the agent “%{name}”", name: d["name"])
      "agent_deleted" -> gettext("Deleted the agent “%{name}”", name: d["name"])
      "exported" -> gettext("Exported all data")
      "invite_link_created" -> gettext("Made an invite link for “%{title}”", title: d["title"])
      "invite_link_turned_off" -> gettext("Turned off the invite link for “%{title}”", title: d["title"])
      "joined_by_link" -> gettext("Joined “%{title}” with an invite link", title: d["title"])
      "someone_joined_by_link" -> gettext("%{name} joined “%{title}” with your invite link", name: d["name"], title: d["title"])
      # A self-hosted server's people (Wx.People): what an admin did, then what was done to you.
      "person_added" -> gettext("Added %{who} to this server", who: who(d))
      "person_link" -> gettext("Made a sign-in link for %{who}", who: who(d))
      "person_signed_out" -> gettext("Signed %{who} out everywhere", who: who(d))
      "person_made_admin" -> gettext("Made %{who} an admin of this server", who: who(d))
      "person_made_member" -> gettext("Made %{who} a member of this server", who: who(d))
      "person_removed" -> gettext("Removed %{who} from this server", who: who(d))
      "added_to_server" -> gettext("%{by} added you to this server", by: by(d))
      "sign_in_link" -> gettext("%{by} made a sign-in link for your account", by: by(d))
      "signed_out_everywhere" -> gettext("%{by} signed you out everywhere", by: by(d))
      "made_admin" -> gettext("%{by} made you an admin of this server", by: by(d))
      "made_member" -> gettext("%{by} made you a member of this server", by: by(d))
      other -> String.replace(other, "_", " ")
    end
  end

  defp who(%{"name" => name, "email" => email}) when is_binary(email), do: "#{name} (#{email})"
  defp who(d), do: d["name"]
  defp by(d), do: d["by"] || gettext("Whoever runs this server")

  # ── Devices ──────────────────────────────────────────────────────────────

  @doc "The account's devices (tokens), most recently used first."
  def devices(%User{id: id}) do
    cutoff = cutoff()

    ApiToken
    |> where([t], t.user_id == ^id and coalesce(t.last_used_at, t.created_at) > ^cutoff)
    |> order_by([t], desc: coalesce(t.last_used_at, t.created_at))
    |> Repo.all()
    |> Enum.map(&%{id: &1.id, name: &1.name || gettext("Unnamed device"), created_at: &1.created_at, last_used_at: &1.last_used_at})
  end

  @doc """
  The app a request comes from, by its token's hash: the channel says it before it runs one, so
  `GET /devices` can tell an app which device it is.
  """
  def put_this_device(token_hash), do: Process.put(:wx_token_hash, token_hash)
  def this_device_id, do: with(hash when is_binary(hash) <- Process.get(:wx_token_hash), do: Repo.one(from t in ApiToken, where: t.token_hash == ^hash, select: t.id))

  @doc "What a device is, by its name (its icon; fixtures/devices.json): an app's, a browser's or `wx`'s."
  def kind(name) do
    cond do
      name == "Web" or WxWeb.Browser.name?(name) -> :web
      name == "wx" or String.starts_with?(name, "wx ") -> :terminal
      name =~ "iPhone" -> :phone
      name =~ "iPad" -> :tablet
      true -> :computer
    end
  end

  @doc "When a device was last used, in words (fixtures/devices.json)."
  def last_used(%Date{} = day, %Date{} = today) do
    case Date.diff(today, day) do
      days when days <= 0 -> "Today"
      1 -> "Yesterday"
      days -> "#{days} days ago"
    end
  end

  @doc "The id of the device signed in with this token, as `devices/1` has it, or nil."
  def device_id(token) when is_binary(token), do: Repo.one(from t in ApiToken, where: t.token_hash == ^Wx.Accounts.hash_token(token), select: t.id)

  @doc "Logs a sign-in, and emails existing accounts about the new device."
  def signed_in(user, device, method, new_user?) do
    record(user, :signed_in, device: device, method: method)
    unless new_user? or user.kind == "agent" do
      user |> Wx.Emails.new_sign_in(device, method) |> Wx.Mailer.send("new_sign_in")
    end

    :ok
  end

  @doc "Signs a device out (its token stops working, its sockets close)."
  def revoke_device(%User{id: user_id} = user, id) do
    with true <- is_binary(id) and Wx.UUIDv7.valid?(id) || {:error, :not_found},
         %ApiToken{} = token <- Repo.get_by(ApiToken, id: id, user_id: user_id) || {:error, :not_found} do
      Repo.delete!(token)
      WxWeb.UserSocket.disconnect_token_hash(token.token_hash)
      record(user, :device_revoked, device: token.name)
      :ok
    end
  end

  @doc "Tokens older than this (since last use) no longer work."
  def cutoff, do: DateTime.add(DateTime.utc_now(), -@idle_days * 86_400)
end
