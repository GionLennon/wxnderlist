defmodule Wx.Notes do
  @moduledoc """
  Server-side note writing (for remote MCP). It behaves like a client: edit
  the Automerge document, send it with the revision it read, and on a 409
  merge the current document in (keeping both edits) and resend. Writes go
  through `Wx.Api.Router`, so permissions, bumps and live updates are the
  usual ones, and apps merge the new body into their copies.
  """

  alias Wx.{Automerge, Repo}
  alias Wx.Api.Router

  @retries 3

  @doc "Adds a note to a to-do. Returns the note."
  def add(user, task_id, text) do
    body = Automerge.new_doc(text)
    params = Automerge.projections(text) |> Map.merge(%{"id" => Wx.UUIDv7.generate(), "task_id" => task_id, "body" => Base.encode64(body)})

    case Router.call("POST", "notes", params, user) do
      {:ok, %{object: note}} -> {:ok, note}
      {:error, _status, body} -> {:error, message(body)}
    end
  end

  @doc "Replaces a note's text (as fine-grained edits)."
  def set_text(user, note_id, text), do: edit(user, note_id, fn _old -> text end)

  @doc "Checks or unchecks the nth checklist item (1-based)."
  def set_checked(user, note_id, n, checked), do: edit(user, note_id, &Automerge.set_checked(&1, n, checked))

  @doc "Applies `fun` (old text -> new text) to the note the user can see."
  def edit(user, note_id, fun) do
    case Wx.ListItems.by_ids(user, :note, [note_id]) do
      [note] -> edit_from(user, note, fun)
      [] -> {:error, "No note #{note_id}"}
    end
  end

  @doc "Like `edit/3`, starting from a copy of the note read earlier (which may be stale)."
  def edit_from(user, %Wx.Note{} = note, fun) do
    body = Automerge.set_text(note.body, fun.(Automerge.text(note.body)))
    save(user, note.id, note.revision, body, @retries)
  end

  defp save(user, id, revision, body, tries) do
    params = body |> Automerge.text() |> Automerge.projections() |> Map.merge(%{"revision" => revision, "body" => Base.encode64(body)})

    case Router.call("PUT", "notes/#{id}", params, user) do
      {:ok, %{object: note}} ->
        {:ok, note}

      {:error, 409, %{current: current}} when tries > 0 ->
        # Someone saved in between: keep both edits and try again.
        merged = Automerge.merge(Base.decode64!(current.body), body)
        save(user, id, current.revision, merged, tries - 1)

      {:error, _status, body} ->
        {:error, message(body)}
    end
  end

  defp message(%{message: m}), do: m
  defp message(%{error: e}), do: to_string(e)
  defp message(other), do: inspect(other)

  @doc false
  def reload(id), do: Repo.get(Wx.Note, id)
end
