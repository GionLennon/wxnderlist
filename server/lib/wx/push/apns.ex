defmodule Wx.Push.APNs do
  @moduledoc """
  Apple Push Notification service, token-based (a `.p8` key), over HTTP/2.
  See docs/push.md. Off unless configured
  (config/runtime.exs reads `APNS_KEY` or `APNS_KEY_PATH`, `APNS_KEY_ID`,
  `APNS_TEAM_ID`, `APNS_TOPIC`):

      config :wxnderlist, :apns,
        key: "-----BEGIN PRIVATE KEY-----…", key_id: "ABC123", team_id: "TEAM123",
        topic: "app.wxlist", req_options: []

  Each device says which environment it's in ("sandbox" for development-signed
  builds) and which app it is: its bundle id is the topic, if it's `topic` or
  `topic` + ".dev"/a suffix of ours (else `topic`).
  """
  require Logger
  alias Wx.Push.JWT

  @hosts %{
    "sandbox" => "https://api.sandbox.push.apple.com",
    "production" => "https://api.push.apple.com"
  }
  # APNs wants a provider token reused for up to an hour, and refused if refreshed too often.
  @token_ttl_s 50 * 60

  def configured?, do: match?([_ | _], config()) and config()[:key] not in [nil, ""]

  defp config, do: Application.get_env(:wxnderlist, :apns, [])

  @doc "The APNs topic for a device: its own bundle id when it's ours (the topic, or the topic plus a suffix), else the topic."
  def topic(bundle_id) do
    base = config()[:topic] || "app.wxlist"
    if is_binary(bundle_id) and (bundle_id == base or String.starts_with?(bundle_id, base <> ".")), do: bundle_id, else: base
  end

  @doc """
  The request body for one alert: the visible title and body, the to-do (or
  list) it's about for a tap to open, `thread-id` grouping a list's. No badge:
  each app works its own out.
  """
  def payload(%{} = note) do
    %{
      aps: %{alert: %{title: note.title, body: note.body}, sound: "default", "thread-id": note.thread},
      kind: note.kind,
      task_id: note[:task_id],
      list_id: note[:list_id],
      user_id: note.user_id
    }
    |> Map.reject(fn {_, v} -> is_nil(v) end)
  end

  @doc "Sends one alert. `:ok`, `:gone` (forget this device) or `{:error, reason}`."
  def send(device, note) do
    case answer(device, note) do
      :ok -> :ok
      {:error, {410, _}} -> :gone
      {:error, {400, r}} when r in ~w(BadDeviceToken DeviceTokenNotForTopic) -> :gone
      {:error, {status, reason}} when is_integer(status) ->
        Logger.warning("APNs #{status}: #{inspect(reason)}")
        {:error, {:apns, status}}

      {:error, e} ->
        Logger.warning("APNs failed: #{inspect(e)}")
        {:error, e}
    end
  end

  @doc "Sends one alert and says what APNs answered: `:ok`, `{:error, {status, reason}}` or `{:error, exception}`."
  def answer(%{token: token, environment: env} = device, %{} = note) do
    c = config()
    url = (@hosts[env] || @hosts["production"]) <> "/3/device/" <> token

    options =
      [
        method: :post,
        url: url,
        json: payload(note),
        headers: [
          {"authorization", "bearer " <> provider_token(c)},
          {"apns-topic", topic(Map.get(device, :bundle_id))},
          {"apns-push-type", "alert"},
          {"apns-priority", "10"},
          {"apns-collapse-id", note.collapse}
        ],
        # Never wait forever: one stuck connection would hold up every send after it.
        # Timed out, it fails, is logged, and the next send connects again.
        connect_options: [protocols: [:http2], timeout: 10_000],
        pool_timeout: 10_000,
        receive_timeout: 15_000,
        retry: false
      ]
      |> Keyword.merge(c[:req_options] || [])

    case Req.request(options) do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {status, reason(body)}}
      {:error, e} -> {:error, e}
    end
  end

  # Apple doesn't say its answer is JSON, so it can arrive as text.
  defp reason(%{"reason" => reason}), do: reason

  defp reason(text) when is_binary(text) do
    case Jason.decode(text) do
      {:ok, %{"reason" => reason}} -> reason
      _ -> text
    end
  end

  defp reason(other), do: inspect(other)

  defp provider_token(c) do
    now = System.system_time(:second)
    cache_key = {__MODULE__, c[:key_id], c[:team_id], :erlang.phash2(c[:key])}

    case :persistent_term.get(cache_key, nil) do
      {token, made} when now - made < @token_ttl_s ->
        token

      _ ->
        key = JWT.private_key_from_pem(c[:key])
        token = JWT.sign(%{alg: "ES256", kid: c[:key_id]}, %{iss: c[:team_id], iat: now}, key)
        :persistent_term.put(cache_key, {token, now})
        token
    end
  end
end
