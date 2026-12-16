defmodule Wx.AppleKeys do
  @moduledoc """
  Apple's public keys for Sign in with Apple, kept fresh in the background so a
  sign-in never waits on Apple: it reads what's here (`keys/0`).

  Fetched when the server starts and every hour after; a failed fetch is tried
  again in a minute and keeps the keys it had. Apple rotates its keys, normally
  publishing a new one before signing with it, so the hourly fetch has it in
  time. If a token still names a key we don't have, `Wx.AppleAuth` refuses it
  and calls `nudge/0`: a fetch now, at most once a minute (anyone can send a
  made-up key id), so the next try works.

  One per node: the keys live in `:persistent_term`, which every request reads
  without copying. Tests set `:apple_keys` in the app env, which wins, and
  `:apple_keys_fetch` to false so nothing calls Apple.
  """

  use GenServer
  require Logger

  @url "https://appleid.apple.com/auth/keys"
  @hourly 3600
  @retry 60
  @nudge_every 60

  def start_link(opts \\ []),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @doc "The keys to check tokens with: the app env's (tests), else the last fetched, else none."
  def keys(term \\ __MODULE__) do
    case Application.get_env(:wxnderlist, :apple_keys) do
      keys when is_list(keys) -> keys
      nil -> elem(:persistent_term.get(term, {nil, []}), 1)
    end
  end

  @doc "A token named a key we don't have: fetch now, unless we did in the last minute."
  def nudge(server \\ __MODULE__) do
    if GenServer.whereis(server), do: GenServer.cast(server, :nudge)
    :ok
  end

  @doc false
  # When the next fetch is due, in seconds, after one that got keys (or didn't).
  def next_fetch(got_keys?), do: if(got_keys?, do: @hourly, else: @retry)

  @doc false
  # A nudge fetches when nothing was fetched yet, or the last fetch was a minute ago or more.
  def nudge_fetches?(nil, _now), do: true
  def nudge_fetches?(fetched_at, now), do: now - fetched_at >= @nudge_every

  @impl true
  def init(opts) do
    state = %{
      term: Keyword.get(opts, :name, __MODULE__),
      fetch: Keyword.get(opts, :fetch, &fetch/0),
      tried_at: nil
    }

    if fetching?(), do: send(self(), :fetch)
    {:ok, state}
  end

  defp fetching?, do: Application.get_env(:wxnderlist, :apple_keys_fetch, true)

  @impl true
  def handle_info(:fetch, state) do
    state = refresh(state)
    Process.send_after(self(), :fetch, :timer.seconds(next_fetch(state.got_keys?)))
    {:noreply, state}
  end

  @impl true
  def handle_cast(:nudge, state) do
    if fetching?() and nudge_fetches?(state.tried_at, now()),
      do: {:noreply, refresh(state)},
      else: {:noreply, state}
  end

  defp refresh(state) do
    keys = state.fetch.()
    if keys != [], do: :persistent_term.put(state.term, {now(), keys})
    Map.merge(state, %{tried_at: now(), got_keys?: keys != []})
  end

  defp now, do: System.monotonic_time(:second)

  defp fetch do
    case Req.get(@url, retry: false, receive_timeout: 5_000) do
      {:ok, %{status: 200, body: %{"keys" => [_ | _] = keys}}} ->
        keys

      other ->
        Logger.warning("Apple's sign-in keys couldn't be fetched: #{inspect(other, limit: 5)}")
        []
    end
  end
end
