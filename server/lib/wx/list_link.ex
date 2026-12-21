defmodule Wx.ListLink do
  @moduledoc """
  A link to a list (Copy Link): `wx://list/<id>` in the apps, `https://<server>/app/lists/<id>` on
  the web. It opens the list for someone who's on it; it lets nobody in (an invite link does).

  `id/1` reads either, `wxnderlist://list/<id>` and a bare id (nil for anything else). The MCP
  tools take a list this way. The same as WxCore's `ListLink`: fixtures/list_links.json.
  """

  def link(id), do: "wx://list/" <> id
  def web_path(id), do: "/app/lists/" <> id

  def id(text), do: Wx.TaskLink.read(text, &from/2)

  defp from({:app, "list"}, [id]), do: id
  defp from(:web, ["app", "lists", id]), do: id
  defp from(_, _), do: nil
end
