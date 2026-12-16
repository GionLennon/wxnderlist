defmodule WxWeb.PageChannel do
  @moduledoc """
  Live co-editing of one to-do's page, on `page:<id>`. Works like
  `WxWeb.NoteChannel`: clients with the page open push `"changes"` (Automerge
  changes, base64) and `"cursor"` events, and the server relays them to the
  other open copies without parsing them. Saving still goes through the
  normal revisioned `PUT /pages/:id`.
  """

  use Phoenix.Channel

  # Who may join, type and listen: WxWeb.LiveDoc.
  intercept ["changes", "cursor"]

  @impl true
  def join("page:" <> id, _payload, socket), do: WxWeb.LiveDoc.join(:page, id, socket)

  @impl true
  def handle_in(event, payload, socket), do: WxWeb.LiveDoc.handle_in(event, payload, socket)

  @impl true
  def handle_out(event, message, socket), do: WxWeb.LiveDoc.handle_out(event, message, socket)
end
