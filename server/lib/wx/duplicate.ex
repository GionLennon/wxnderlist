defmodule Wx.Duplicate do
  @moduledoc """
  Duplicate a list: a new list you own with copies of the open to-dos (title,
  star, due date, repeat, order) with their pages, links and subtasks. Not the members, comments,
  files, completed to-dos or assignments: a fresh start.

  Built on the same writes as any client (`Wx.Api.Router`), so permissions,
  locking and revision bumps are the usual ones. The client gives the new
  list's id (ids are client-generated); the to-dos get new ids here.
  """

  import Ecto.Query
  alias Wx.{Repo, Task}
  alias Wx.Api.Router

  def list(user, list_id, params) do
    with true <- Wx.Sync.Reads.readable_list?(user, list_id) || {:error, 404, %{error: "not_found"}},
         %Wx.List{} = source <- Repo.get(Wx.List, list_id),
         title = blank(params["title"]) || "#{if source.is_inbox, do: "Inbox", else: source.title} (copy)",
         {:ok, %{object: list} = reply} <- Router.call("POST", "lists", %{"id" => params["id"], "title" => title, "shopping" => source.shopping}, user) do
      copy(user, list_id, list, reply)
    else
      nil -> {:error, 404, %{error: "not_found"}}
      other -> other
    end
  end

  # All of it or none: past a limit (docs/limits.md) the new list goes again, with the reason.
  defp copy(user, list_id, list, reply) do
    tasks =
      Task
      |> where([t], t.list_id == ^list_id and is_nil(t.deleted_at) and not t.completed)
      |> order_by([t], [fragment("? COLLATE \"C\"", t.position), t.id])
      |> Repo.all()

    for t <- tasks do
      new_id = Wx.UUIDv7.generate()

      must(Router.call("POST", "tasks", %{
          "id" => new_id,
          "list_id" => list.id,
          "title" => Wx.Task.fit_title(t.title),
          "starred" => t.starred,
          "aisle" => t.aisle,
          "amount" => t.amount,
          "due_date" => t.due_date && Date.to_iso8601(t.due_date),
          "recurrence_type" => t.recurrence_type,
          "recurrence_interval" => t.recurrence_interval,
          "recurrence_days" => t.recurrence_days
        }, user))

      # Old id => new id, so the page's blocks can point at the copies.
      links =
        for l <- Repo.all(from l in Wx.Link, where: l.task_id == ^t.id and is_nil(l.deleted_at), order_by: [l.position, l.id]) do
          copy_id = Wx.UUIDv7.generate()

          must(Router.call("POST", "links", %{"id" => copy_id, "task_id" => new_id, "url" => l.url, "title" => l.title,
              "description" => l.description, "image_url" => l.image_url, "site_name" => l.site_name, "position" => l.position}, user))

          {l.id, copy_id}
        end

      subtasks =
        for s <- Repo.all(from s in Wx.Subtask, where: s.task_id == ^t.id and is_nil(s.deleted_at), order_by: [s.position, s.id]) do
          copy_id = Wx.UUIDv7.generate()

          must(Router.call("POST", "subtasks", %{"id" => copy_id, "task_id" => new_id, "title" => s.title,
              "completed" => s.completed, "position" => s.position}, user))

          {s.id, copy_id}
        end

      copy_page(user, t.id, new_id, Map.new(links ++ subtasks))
    end

    {:ok, Map.put(reply, :tasks, length(tasks))}
  catch
    {:not_copied, error} ->
      Router.call("DELETE", "lists/#{list.id}", %{"revision" => Repo.get!(Wx.List, list.id).revision}, user)
      error
  end

  defp must({:ok, _}), do: :ok
  defp must({:error, message}), do: throw({:not_copied, {:error, 422, %{error: "invalid", message: message}}})
  defp must(error), do: throw({:not_copied, error})

  # The page, as a fresh document (the copy doesn't carry the original's
  # history) whose blocks point at the copies (set_ref); files and old note
  # rows aren't copied, so their blocks go (remove).
  defp copy_page(user, task_id, new_task_id, new_ids) do
    case Repo.one(from p in Wx.Page, where: p.task_id == ^task_id and is_nil(p.deleted_at)) do
      nil ->
        :ok

      page ->
        blocks = Wx.Pages.remap(page.body, &new_ids[&1]) |> Wx.Automerge.page_blocks()
        must(Wx.Pages.create(user, new_task_id, blocks))
    end
  end

  defp blank(nil), do: nil
  defp blank(s), do: if(String.trim(s) == "", do: nil, else: String.trim(s))
end
