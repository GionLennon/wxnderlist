defmodule Wx.MCP.Settings do
  @moduledoc """
  The signed-in person's own settings over remote MCP (`settings` and
  `update_settings`), for an assistant acting as them ("As me"), never for an
  agent (an agent's settings are nobody's to change by chat). The remote
  server offers these; `wx mcp` doesn't (they're not in fixtures/mcp_tools.json).

  Only the settings a person picks in Settings are here: appearance, smart
  lists, general and notifications. Internal ones (`activity_read_at`, the
  background photo, retired keys) aren't. `time_zone` is read only: the apps
  write it from the device.

  Writes go through the API (`PUT /settings`, all or none), so the values
  allowed are fixtures/settings.json's, the rows sync like any device's
  change, and the person's other devices update live. Choosing a theme keeps
  the font on screen, as in the apps (`Wx.Theme.settings_to_choose/3`).
  """

  import Ecto.Query, only: [from: 2]
  alias Wx.{Repo, User, Web}

  @smart [
    {"today", "Today (to-dos due today, and overdue ones)"},
    {"tomorrow", "Tomorrow (to-dos due tomorrow)"},
    {"agents", "Agents (to-dos assigned to their agents)"},
    {"starred", "Starred"},
    {"assigned", "Assigned to me"},
    {"all", "All (every open to-do)"},
    {"completed", "Completed"}
  ]

  # {key, description}; the allowed values come from fixtures/settings.json (`Wx.Setting.allowed/0`),
  # except theme: only the built-in themes (the older names are accepted from older apps only).
  @writable [
              {"theme",
               "The colour theme on all their devices. Choosing a theme changes only the colours: the font on screen stays (set font to theme for the theme's own font)."},
              {"appearance", "Light or dark: system follows each device's light or dark mode; light or dark always."},
              {"font", "The font: theme (the theme's own), rounded, serif, mono or grotesk."}
            ] ++
              for({kind, label} <- @smart,
                do:
                  {"smart_list." <> kind,
                   "The #{label} smart list in the sidebar: show (always), auto (only when it has to-dos) or hide."}
              ) ++
              [
                {"new_todo_position", "Where a new to-do goes in a list: top or bottom."},
                {"smart_dates",
                 "Read dates and repeats from what they type when adding a to-do (\"call mom tomorrow at 5pm\", \"every week\"): true, or false to keep titles as typed."},
                {"sounds", "Play a sound when they complete a to-do: true or false."},
                {"badge",
                 "The app icon's badge on Mac and iPhone: overdue_today (how many are due today or overdue), inbox (open to-dos in their Inbox) or off."},
                {"start_week", "The first day of the week in calendars: monday, sunday or saturday."},
                {"language", "The language of the texts in the apps and the web: system (follows each device), en or de."},
                {"email_notifications",
                 "Email them when they're away (no app open and no device that takes push notifications): true or false. The switch for email only."},
                {"notify_reminders", "Tell them about reminders (email): true or false."},
                {"notify_comments",
                 "Tell them about comments and @mentions on their to-dos (push and email): true or false."},
                {"notify_activity",
                 "Tell them about activity in shared lists: invitations, assignments, people joining by link (push and email): true or false."}
              ]

  @keys Enum.map(@writable, &elem(&1, 0))
  @booleans for({key, _} <- @writable, Wx.Setting.allowed()[key] == ["true", "false"], do: key)
  def keys, do: @keys

  @doc "The values a setting may be set to here (as strings; true/false ones are booleans in the tools)."
  def values("theme"), do: Wx.Theme.names()
  def values(key) when key in @keys, do: Map.fetch!(Wx.Setting.allowed(), key)

  defp schema(key, description) do
    if key in @booleans,
      do: %{type: "boolean", description: description},
      else: %{type: "string", enum: values(key), description: description}
  end

  defp tool(name, desc, props, read_only) do
    %{name: name, description: desc, inputSchema: %{type: "object", properties: props, required: []}, annotations: %{readOnlyHint: read_only}}
  end

  @doc "The tools, for a person's connection: reading, and (with Write) changing."
  def tools(can_write) do
    read =
      tool(
        "settings",
        "Your settings (the signed-in person's, the same on all their devices): " <>
          Enum.map_join(@writable, " ", fn {key, desc} -> "#{key}: #{desc}" end) <>
          " time_zone (read only; the apps set it from the device): their IANA time zone, like America/New_York, or null when not known yet. " <>
          "Answers with settings: each one's current value (true/false ones as booleans; never-changed ones are the defaults). " <>
          "Change them with update_settings when they ask (it needs this connection's Write permission).",
        %{},
        true
      )

    write =
      tool(
        "update_settings",
        "Change your settings (the signed-in person's), on all their devices. Give only the ones to change; they're all saved or none is. " <>
          "Only change what they asked for. Answers with updated (the keys that changed) and settings (every value now, as the settings tool shows).",
        Map.new(@writable, fn {key, desc} -> {key, schema(key, desc)} end),
        false
      )

    remove =
      tool(
        "remove_picture",
        "Remove your profile picture (the signed-in person's), for everyone who sees it: their initials show instead. It can't be brought back, only added again in the app. " <>
          "Only when they ask. Answers with removed: false when there was none.",
        %{},
        false
      )

    if can_write, do: [read, write, remove], else: [read]
  end

  def names, do: ~w(settings update_settings remove_picture)

  def call(_name, _args, %User{kind: kind}) when kind != "person",
    do: {:error, "Only an assistant acting as a person can read or change their settings."}

  def call("settings", _args, user), do: {:ok, %{settings: current(user)}}

  def call("update_settings", args, user) when is_map(args) do
    # Some clients wrap the changes in an object of their own.
    args = if is_map(args["settings"]) and map_size(args) == 1, do: args["settings"], else: args

    with {:ok, changes} <- parse(args),
         {:ok, updated} <- write(user, changes, 2) do
      {:ok, %{updated: updated, settings: current(user)}}
    end
  end

  def call("remove_picture", _args, %User{} = user) do
    case Wx.Repo.get!(User, user.id) do
      %User{avatar_key: nil} -> {:ok, %{removed: false}}
      me -> with {:ok, _} <- Web.api(me, "PUT", "users/#{me.id}", %{"revision" => me.revision, "avatar_key" => nil}), do: {:ok, %{removed: true}}
    end
  end

  def call("update_settings", _args, _user), do: {:error, "Give the settings to change, like {\"theme\": \"Mint\"}."}

  @doc "Every readable setting's value now: the stored one, else the default (as the apps draw it)."
  def current(%User{} = user) do
    stored = stored(user)

    values =
      Map.new(@keys, fn
        key when key in @booleans -> {key, effective(stored, key) == "true"}
        key -> {key, effective(stored, key)}
      end)

    Map.put(values, "time_zone", if(effective(stored, "time_zone") == "", do: nil, else: effective(stored, "time_zone")))
  end

  # A setting as the apps draw it, as a string.
  defp effective(stored, key) do
    value = stored[key] && stored[key].value

    case key do
      # An older theme's name shows as the theme it became.
      "theme" -> Wx.Theme.get(value || Wx.Setting.default("theme")).name
      # Never chose an appearance: an older dark theme stays dark.
      "appearance" -> value || Wx.Theme.default_appearance(stored["theme"] && stored["theme"].value)
      _ -> value || Wx.Setting.default(key)
    end
  end

  defp stored(user) do
    Repo.all(from s in Wx.Setting, where: s.user_id == ^user.id and is_nil(s.deleted_at))
    |> Map.new(&{&1.key, &1})
  end

  defp parse(args) when map_size(args) == 0, do: {:error, "Give at least one setting to change, like {\"theme\": \"Mint\"}."}

  defp parse(args) do
    Enum.reduce_while(args, {:ok, %{}}, fn {key, value}, {:ok, acc} ->
      case value(key, value) do
        {:ok, v} -> {:cont, {:ok, Map.put(acc, key, v)}}
        error -> {:halt, error}
      end
    end)
  end

  defp value("time_zone", _), do: {:error, "time_zone can't be changed here: the apps set it from the device's time zone."}

  defp value(key, value) when key in @booleans do
    case value do
      b when is_boolean(b) -> {:ok, to_string(b)}
      s when s in ["true", "false"] -> {:ok, s}
      _ -> {:error, "#{key} is true or false."}
    end
  end

  defp value(key, value) when key in @keys do
    if value in values(key), do: {:ok, value}, else: {:error, "#{key} is one of: #{Enum.join(values(key), ", ")}."}
  end

  defp value(key, _), do: {:error, "#{inspect(key)} isn't a setting that can be changed here. The settings are: #{Enum.join(@keys, ", ")}."}

  # The rows to write, through PUT /settings (all or none). Another device writing the same
  # setting at once makes it refuse (a conflict, or that key's new row taken): read again, once.
  defp write(user, changes, tries) do
    stored = stored(user)

    # Choosing a theme keeps the font on screen, unless they chose a font too.
    writes =
      case Map.pop(changes, "theme") do
        {nil, changes} ->
          changes

        {name, rest} ->
          stored["theme"]
          |> then(&(&1 && &1.value))
          |> Wx.Theme.settings_to_choose(stored["font"] && stored["font"].value, name)
          |> Map.new()
          |> Map.merge(rest)
      end

    items =
      for {key, value} <- Enum.sort(writes), effective(stored, key) != value do
        case stored[key] do
          nil -> %{"id" => Web.new_id(), "key" => key, "value" => value}
          s -> %{"id" => s.id, "key" => key, "value" => value, "revision" => s.revision}
        end
      end

    case items do
      [] ->
        {:ok, []}

      items ->
        case Web.api(user, "PUT", "settings", %{"settings" => items}) do
          {:ok, _} -> {:ok, items |> Enum.map(& &1["key"]) |> Enum.sort()}
          {:error, _} when tries > 1 -> write(user, changes, tries - 1)
          {:error, message} -> {:error, "Couldn't change the settings: #{message}"}
        end
    end
  end
end
