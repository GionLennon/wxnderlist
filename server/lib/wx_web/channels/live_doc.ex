defmodule WxWeb.LiveDoc do
  @moduledoc """
  The shared rules for live co-editing on `note:<id>` and `page:<id>`
  (`WxWeb.NoteChannel`, `WxWeb.PageChannel`). The server relays Automerge
  changes without reading them, but it does check who may take part:

  - Joining needs read access to the note or page.
  - Sending `"changes"` needs edit access (a viewer or commenter can't type
    into someone else's open note). `"cursor"` needs only read access.
  - Each listener's access is checked again every few seconds, so someone
    removed from the list (or whose to-do moved somewhere they can't see)
    stops hearing the typing and is dropped from the topic.
  """

  alias Wx.Permissions
  alias Wx.Sync.Reads

  # Tests check sooner (config/test.exs), so they needn't wait seconds.
  defp recheck_ms, do: Application.get_env(:wxnderlist, :live_doc_recheck_ms, 5_000)

  def join(type, id, socket) do
    case Wx.UUIDv7.valid?(id) && Wx.ListItems.by_ids(socket.assigns.user, type, [id]) do
      [_row] -> {:ok, Phoenix.Socket.assign(socket, doc: {type, id}, checked_at: now(), allowed: true)}
      _ -> {:error, %{reason: "not_found"}}
    end
  end

  def handle_in(event, %{"data" => data}, socket) when event in ["changes", "cursor"] and is_binary(data) do
    needs = if event == "changes", do: :write_tasks, else: :read

    if can?(socket, needs) do
      Phoenix.Channel.broadcast_from!(socket, event, %{data: data, from: socket.assigns.user.id})
      {:reply, :ok, socket}
    else
      {:reply, {:error, %{reason: "forbidden"}}, socket}
    end
  end

  def handle_in(_event, _payload, socket), do: {:reply, {:error, %{reason: "bad_request"}}, socket}

  @doc "Before passing a relayed message on: still allowed to read? (checked at most every few seconds)"
  def handle_out(event, message, socket) do
    socket =
      if now() - socket.assigns.checked_at > recheck_ms(),
        do: Phoenix.Socket.assign(socket, checked_at: now(), allowed: can?(socket, :read)),
        else: socket

    if socket.assigns.allowed do
      Phoenix.Channel.push(socket, event, message)
      {:noreply, socket}
    else
      {:stop, :normal, socket}
    end
  end

  defp can?(socket, action) do
    {type, id} = socket.assigns.doc
    user = socket.assigns.user

    case Wx.ListItems.by_ids(user, type, [id]) do
      [row] -> Permissions.can?(Reads.membership_in_list(user, row.list_id), action)
      _ -> false
    end
  end

  defp now, do: System.monotonic_time(:millisecond)
end
