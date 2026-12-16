defmodule WxWeb.ListChannel do
  @moduledoc """
  Presence for one list, on `list:<id>`: the apps join it while the list is
  open and push `"open"` with the item they have open (or nil), and `"idle"`
  with `%{idle: true | false}` when they go idle or come back. Everyone on
  the topic gets `"presence"`: the whole list of who's here and what they have
  open, after every change (no diffs to apply). Only people who can read the
  list can join, and that's checked again while they listen (as WxWeb.LiveDoc
  does): someone removed from the list stops hearing, and stops being here.
  """
  use Phoenix.Channel
  alias Wx.Presence
  alias Wx.Sync.Reads

  # Tests check sooner (config/test.exs), so they needn't wait seconds.
  defp recheck_ms, do: Application.get_env(:wxnderlist, :live_doc_recheck_ms, 5_000)

  @impl true
  def join("list:" <> list_id, _payload, socket) do
    if Wx.UUIDv7.valid?(list_id) and Reads.readable_list?(socket.assigns.user, list_id) do
      send(self(), :after_join)
      {:ok, assign(socket, list_id: list_id, checked_at: now())}
    else
      {:error, %{reason: "not_found"}}
    end
  end

  @impl true
  def handle_info(:after_join, socket) do
    {:ok, _} = Presence.track(socket, socket.assigns.user.id, %{open: nil, idle: false})
    push(socket, "presence", %{people: Presence.summary(socket.assigns.list_id)})
    {:noreply, socket}
  end

  @impl true
  def handle_in("open", payload, socket) do
    open = with id when is_binary(id) <- payload["task_id"], true <- Wx.UUIDv7.valid?(id), do: id, else: (_ -> nil)
    {:ok, _} = Presence.update(socket, socket.assigns.user.id, &Map.put(&1, :open, open))
    {:reply, :ok, socket}
  end

  def handle_in("idle", %{"idle" => idle}, socket) when is_boolean(idle) do
    {:ok, _} = Presence.update(socket, socket.assigns.user.id, &Map.put(&1, :idle, idle))
    {:reply, :ok, socket}
  end

  def handle_in(_event, _payload, socket), do: {:reply, {:error, %{reason: "bad_request"}}, socket}

  # Presence diffs arrive as a broadcast on the topic: send the whole summary instead.
  intercept ["presence_diff"]

  @impl true
  def handle_out("presence_diff", _diff, socket) do
    recheck? = now() - socket.assigns.checked_at > recheck_ms()

    if recheck? and not Reads.readable_list?(socket.assigns.user, socket.assigns.list_id) do
      {:stop, :normal, socket}
    else
      push(socket, "presence", %{people: Presence.summary(socket.assigns.list_id)})
      {:noreply, if(recheck?, do: assign(socket, :checked_at, now()), else: socket)}
    end
  end

  defp now, do: System.monotonic_time(:millisecond)
end
