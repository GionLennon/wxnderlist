defmodule WxWeb.WsClient do
  @moduledoc """
  A real WebSocket client for tests (Mint.WebSocket), speaking Phoenix's v2
  JSON wire format: `[join_ref, ref, topic, event, payload]`, the same frames
  the Swift client sends. Server pushes and replies go to the owner process
  as `{:ws, pid, %{topic:, event:, payload:, ref:}}`; a close arrives as
  `{:ws_closed, pid}`.
  """

  use GenServer

  def connect(port, params \\ %{}) do
    GenServer.start(__MODULE__, {self(), port, params})
    |> case do
      {:ok, pid} -> {:ok, pid}
      {:error, {:shutdown, reason}} -> {:error, reason}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Sends raw text (to test malformed frames)."
  def send_raw(pid, text), do: GenServer.call(pid, {:raw, text})

  @doc "Pushes an event; returns its ref."
  def push(pid, topic, event, payload, join_ref \\ nil), do: GenServer.call(pid, {:push, topic, event, payload, join_ref})

  @doc "Waits for the reply to `ref`: `{status, response}`."
  def await_reply(pid, ref, timeout \\ 2_000) do
    receive do
      {:ws, ^pid, %{event: "phx_reply", ref: ^ref, payload: %{"status" => status, "response" => response}}} -> {status, response}
    after
      timeout -> {:timeout, ref}
    end
  end

  def join(pid, topic, payload \\ %{}) do
    ref = push(pid, topic, "phx_join", payload, :self)
    await_reply(pid, ref)
  end

  def call(pid, topic, event, payload, timeout \\ 2_000), do: await_reply(pid, push(pid, topic, event, payload, join_ref(pid, topic)), timeout)

  @doc "An API request over the socket, like the apps make."
  def request(pid, user_id, method, path, params \\ %{}) do
    call(pid, "user:#{user_id}", "request", %{"method" => method, "path" => path, "params" => params}, 5_000)
  end

  def join_ref(pid, topic), do: GenServer.call(pid, {:join_ref, topic})
  def close(pid), do: GenServer.stop(pid, :normal)

  # ── Server ───────────────────────────────────────────────────────────────

  @impl true
  def init({owner, port, params}) do
    query = URI.encode_query(Map.put(params, "vsn", "2.0.0"))

    with {:ok, conn} <- Mint.HTTP.connect(:http, "localhost", port, protocols: [:http1]),
         {:ok, conn, ref} <- Mint.WebSocket.upgrade(:ws, conn, "/socket/websocket?" <> query, []),
         {:ok, conn, status, headers} <- await_upgrade(conn, ref, nil, []),
         {:ok, conn, websocket} <- Mint.WebSocket.new(conn, ref, status, headers) do
      {:ok, %{owner: owner, conn: conn, ref: ref, ws: websocket, next: 1, joins: %{}}}
    else
      {:error, _conn, %Mint.WebSocket.UpgradeFailureError{status_code: status}} -> {:stop, {:shutdown, {:upgrade_failed, status}}}
      {:error, _conn, reason} -> {:stop, {:shutdown, reason}}
      {:error, reason} -> {:stop, {:shutdown, reason}}
    end
  end

  defp await_upgrade(conn, ref, status, headers) do
    receive do
      message ->
        case Mint.WebSocket.stream(conn, message) do
          {:ok, conn, responses} ->
            {status, headers, done} =
              Enum.reduce(responses, {status, headers, false}, fn
                {:status, ^ref, s}, {_, h, d} -> {s, h, d}
                {:headers, ^ref, h}, {s, _, d} -> {s, h, d}
                {:done, ^ref}, {s, h, _} -> {s, h, true}
                _, acc -> acc
              end)

            if done, do: {:ok, conn, status, headers}, else: await_upgrade(conn, ref, status, headers)

          {:error, conn, reason, _} ->
            {:error, conn, reason}
        end
    after
      3_000 -> {:error, :upgrade_timeout}
    end
  end

  @impl true
  def handle_call({:push, topic, event, payload, join_ref}, _from, state) do
    ref = Integer.to_string(state.next)
    join_ref = if join_ref == :self, do: ref, else: join_ref
    state = if event == "phx_join", do: put_in(state.joins[topic], ref), else: state
    {:ok, state} = send_frame(state, Jason.encode!([join_ref, ref, topic, event, payload]))
    {:reply, ref, %{state | next: state.next + 1}}
  end

  def handle_call({:raw, text}, _from, state) do
    {:ok, state} = send_frame(state, text)
    {:reply, :ok, state}
  end

  def handle_call({:join_ref, topic}, _from, state), do: {:reply, state.joins[topic], state}

  @impl true
  def handle_info(message, state) do
    case Mint.WebSocket.stream(state.conn, message) do
      {:ok, conn, responses} ->
        state = %{state | conn: conn}

        Enum.reduce_while(responses, {:noreply, state}, fn
          {:data, _ref, data}, {:noreply, state} ->
            {:ok, ws, frames} = Mint.WebSocket.decode(state.ws, data)
            state = %{state | ws: ws}

            if Enum.any?(frames, &match?({:close, _, _}, &1)) do
              send(state.owner, {:ws_closed, self()})
              {:halt, {:stop, :normal, state}}
            else
              for {:text, text} <- frames do
                [join_ref, ref, topic, event, payload] = Jason.decode!(text)
                send(state.owner, {:ws, self(), %{join_ref: join_ref, ref: ref, topic: topic, event: event, payload: payload}})
              end

              {:cont, {:noreply, state}}
            end

          _, acc ->
            {:cont, acc}
        end)

      {:error, _conn, _reason, _} ->
        send(state.owner, {:ws_closed, self()})
        {:stop, :normal, state}

      :unknown ->
        {:noreply, state}
    end
  end

  defp send_frame(state, text) do
    {:ok, ws, data} = Mint.WebSocket.encode(state.ws, {:text, text})
    {:ok, conn} = Mint.WebSocket.stream_request_body(state.conn, state.ref, data)
    {:ok, %{state | ws: ws, conn: conn}}
  end
end
