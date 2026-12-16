defmodule Wx.ListText do
  @moduledoc """
  A list as plain text, for Copy List as Text (WxCore
  `Store.listAsText`): the title, then one line per item in the user's sort
  (open only, unless completed ones are asked for), then its subtasks
  indented under it. fixtures/list_as_text.json holds the shared cases.
  """

  import Ecto.Query
  alias Wx.Repo

  @doc """
  The text for a title and its items, in order. Each item is a map with
  `title`, `completed`, `due_date` (a Date, an ISO string or nil), `starred`
  and `checklists` (lists of `%{"text", "checked"}`: its subtasks, in order, as one).
  """
  def format(title, items, include_completed \\ false) do
    lines =
      for t <- items, include_completed or not t.completed, reduce: [title] do
        acc ->
          line = "#{mark(t.completed)} #{t.title}"
          line = if t.due_date, do: line <> " (due #{date(t.due_date)})", else: line
          line = if t.starred, do: line <> " ★", else: line
          checks = for list <- t.checklists, item <- list, do: "    #{mark(item["checked"] == true)} #{item["text"]}"
          acc ++ [line | checks]
      end

    Enum.join(lines, "\n")
  end

  @doc "A list the user can read, as text (\"\" when it isn't theirs)."
  def for_list(%Wx.User{} = user, list_id, include_completed \\ false) do
    with true <- Wx.UUIDv7.valid?(list_id),
         %Wx.List{deleted_at: nil} = list <- Repo.get(Wx.List, list_id),
         true <- Wx.Sync.Reads.member_of_list?(user, list_id) do
      for_tasks(list.title, Wx.Web.tasks_in_list(user, list_id), include_completed)
    else
      _ -> ""
    end
  end

  @doc "The text for a list's title and its to-dos already read, in the user's sort (reads only their subtasks)."
  def for_tasks(title, tasks, include_completed \\ false) do
    shown = Enum.filter(tasks, &(include_completed or not &1.completed))
    ids = Enum.map(shown, & &1.id)

    subtasks =
      from(s in Wx.Subtask, where: s.task_id in ^ids and is_nil(s.deleted_at), order_by: [fragment("? COLLATE \"C\"", s.position), s.id],
        select: {s.task_id, %{"text" => s.title, "checked" => s.completed}})
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    items =
      Enum.map(shown, &%{title: &1.title, completed: &1.completed, due_date: &1.due_date, starred: &1.starred,
        checklists: if(subtasks[&1.id], do: [subtasks[&1.id]], else: [])})
    format(title, items, include_completed)
  end

  defp mark(true), do: "☑"
  defp mark(_), do: "☐"

  defp date(%Date{} = d), do: Date.to_iso8601(d)
  defp date(d), do: d
end
