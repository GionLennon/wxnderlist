defmodule Wx.TaskLink do
  @moduledoc """
  A link to a to-do (Copy Link): `wx://task/<id>` in the apps, `https://<server>/app/tasks/<id>`
  on the web. Ids are UUIDv7 and the same on every server, so the link needs nothing else.

  `id/1` reads either, `wxnderlist://task/<id>`, the web's `/app/lists/<list>?task=<id>` and a
  bare id, and gives the id lowercase (nil for anything else). The MCP tools take a to-do this
  way. The same as WxCore's `TaskLink`: fixtures/task_links.json.
  """

  @schemes ~w(wx wxnderlist)

  def link(id), do: "wx://task/" <> id
  def web_path(id), do: "/app/tasks/" <> id

  def id(text) when is_binary(text) do
    s = String.trim(text)
    # A Markdown autolink: <wx://task/…>.
    s = if String.starts_with?(s, "<") and String.ends_with?(s, ">"), do: String.slice(s, 1..-2//1), else: s

    uuid(s) || from_url(s)
  end

  def id(_), do: nil

  defp from_url(s) do
    uri = URI.parse(s)
    scheme = uri.scheme && String.downcase(uri.scheme)
    path = String.split(uri.path || "", "/", trim: true)

    cond do
      scheme in @schemes ->
        with "task" <- uri.host && String.downcase(uri.host), [id] <- path, do: uuid(id), else: (_ -> nil)

      scheme in ~w(http https) ->
        case path do
          ["app", "tasks", id] -> uuid(id)
          ["app" | _] -> uri.query && uri.query |> URI.decode_query() |> Map.get("task") |> uuid()
          _ -> nil
        end

      true ->
        nil
    end
  end

  defp uuid(s) when is_binary(s) and byte_size(s) == 36 do
    case Ecto.UUID.cast(s) do
      {:ok, id} -> String.downcase(id)
      :error -> nil
    end
  end

  defp uuid(_), do: nil
end
