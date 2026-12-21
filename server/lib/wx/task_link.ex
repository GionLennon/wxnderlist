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

  def id(text), do: read(text, &from/3)

  defp from({:app, "task"}, [id], _query), do: id
  defp from(:web, ["app", "tasks", id], _query), do: id
  defp from(:web, ["app" | _], query), do: query |> URI.decode_query() |> Map.get("task")
  defp from(_, _, _), do: nil

  @doc """
  The id in `text`: a bare one, or the one `pick` finds in an address, given where it goes
  (`{:app, host}` for wx:// and wxnderlist://, `:web` for https://), its path's parts and, if it
  takes three, the query. Lowercase; nil when there's none. Lists' links are read with it too.
  """
  def read(text, pick) when is_binary(text) do
    s = String.trim(text)
    # A Markdown autolink: <wx://task/…>.
    s = if String.starts_with?(s, "<") and String.ends_with?(s, ">"), do: String.slice(s, 1..-2//1), else: s
    uuid(s) || s |> URI.parse() |> from_uri(pick)
  end

  def read(_, _pick), do: nil

  defp from_uri(uri, pick) do
    scheme = uri.scheme && String.downcase(uri.scheme)
    path = String.split(uri.path || "", "/", trim: true)

    to =
      cond do
        scheme in @schemes -> {:app, String.downcase(uri.host || "")}
        scheme in ~w(http https) -> :web
        true -> nil
      end

    to && uuid(if(is_function(pick, 3), do: pick.(to, path, uri.query || ""), else: pick.(to, path)))
  end

  defp uuid(s) when is_binary(s) and byte_size(s) == 36 do
    case Ecto.UUID.cast(s) do
      {:ok, id} -> String.downcase(id)
      :error -> nil
    end
  end

  defp uuid(_), do: nil
end
