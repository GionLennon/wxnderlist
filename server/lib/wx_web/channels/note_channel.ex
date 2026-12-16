defmodule WxWeb.NoteChannel do
  @moduledoc """
  Live co-editing of one note, on `note:<id>`.

  While a note is open, clients join its topic and push `"changes"` (Automerge
  changes, base64) and `"cursor"` events. The server relays them to the other
  open copies without parsing them. Saving still goes through the normal
  revisioned `PUT /notes/:id`; this channel is only the live, ephemeral layer.
  """

  use Phoenix.Channel

  # Who may join, type and listen: WxWeb.LiveDoc.
  intercept ["changes", "cursor"]

  @impl true
  def join("note:" <> id, _payload, socket), do: WxWeb.LiveDoc.join(:note, id, socket)

  @impl true
  def handle_in(event, payload, socket), do: WxWeb.LiveDoc.handle_in(event, payload, socket)

  @impl true
  def handle_out(event, message, socket), do: WxWeb.LiveDoc.handle_out(event, message, socket)
end
