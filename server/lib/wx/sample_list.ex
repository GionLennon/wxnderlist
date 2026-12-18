defmodule Wx.SampleList do
  @moduledoc """
  The list a new account starts with: a few to-dos that teach the app by
  doing (complete, star, dates, a page with subtasks, tags, sharing, agents and
  how to set one up).
  It's an ordinary list; delete it when you're done. Only people signing up
  get it (not agents, development sign-ins or tests).
  """

  alias Wx.Api.Router

  @title "Welcome to Wxnderlist"

  # Words that work on every client: the list is made here at sign-up, before anyone knows
  # whether it's read on the web, a Mac or an iPhone (no "tap", "click", "swipe" or key names
  # alone). Only #home is a tag: any other #word here would make one too.
  @tasks [
    {"Complete a to-do by ticking its box", %{}},
    {"Star what matters most", %{"starred" => true}},
    # Dates are taken only when the date offered is picked (Wx.QuickAdd.suggestion; typing
    # "tomorrow" alone keeps it in the title), so the tip says to pick it.
    {"Add one with a date: type “call mom tomorrow at 5pm”, then pick the date it offers", %{}},
    {"Open this one: its page has subtasks",
     %{page: {"Every to-do has a page: write on it, and add subtasks anyone on the list can tick.", [{"Open a to-do", true}, {"Tick this box", false}, {"Write something of your own", false}]}}},
    {"Group things with tags, like #home, then choose a tag to see them all", %{}},
    {"Share this list to work on it together: look for Share", %{}},
    {"Get help from an agent, like Claude: set one up in Settings ▸ Agents",
     %{page: {"An agent is a helper that works in your lists, like a person you share them with (everyone on the list sees it's yours). Choose Settings ▸ Agents, then Add Agent: its Setup prompt connects Claude, or another AI assistant, to it. Then assign it a to-do, or mention it with @ and its name, and it gets to work and tells you what it did.", []}}},
    {"Drag to reorder, and delete what you don't need (you can undo)", %{}}
  ]

  def title, do: @title

  def create(user) do
    {:ok, %{object: list}} = Router.call("POST", "lists", %{"id" => Wx.UUIDv7.generate(), "title" => @title}, user)

    for {title, opts} <- @tasks do
      id = Wx.UUIDv7.generate()
      params = %{"id" => id, "list_id" => list.id, "title" => title} |> Map.merge(Map.drop(opts, [:page]))
      {:ok, _} = Router.call("POST", "tasks", params, user)
      if opts[:page], do: write_page(user, id, opts[:page])
    end

    {:ok, list}
  end

  # Writing, then its subtasks, placed on the page.
  defp write_page(user, task_id, {text, subtasks}) do
    {blocks, _last} =
      Enum.map_reduce(subtasks, nil, fn {title, done}, last ->
        position = Wx.FractionalIndex.key_between!(last, nil)
        sub_id = Wx.UUIDv7.generate()
        {:ok, _} = Router.call("POST", "subtasks", %{"id" => sub_id, "task_id" => task_id, "title" => title, "completed" => done, "position" => position}, user)
        {Wx.PageBlocks.block("subtask", sub_id), position}
      end)

    {:ok, _} = Wx.Pages.create(user, task_id, [Wx.PageBlocks.text_block(text) | blocks])
  end
end
