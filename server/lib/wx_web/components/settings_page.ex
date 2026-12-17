defmodule WxWeb.SettingsPage do
  @moduledoc """
  What every page of Settings has around it: the sections down the left, and the one that's open on
  the right. `SettingsLive`, `AgentsLive` and `PeopleLive` draw their sections inside `page/1`.

  Each section has an address. `/app/settings` names none: a wide window opens the first one there,
  and a phone shows the list of sections (`data-screen`, app.css). On a phone an opened section has
  the whole screen, with a way back; a page inside a section (one agent, one person) has a way back
  to it on every screen.
  """
  use WxWeb, :html

  # {key, the live view that draws it, its address after /app/settings, its name, its icon}.
  # The names are the Mac's and the iPhone's.
  @groups [
    {nil,
     [
       {:account, :settings, "/account", gettext_noop("Account"), "hero-user-circle"},
       {:devices, :settings, "/devices", gettext_noop("Devices & Security"), "hero-computer-desktop"},
       {:notifications, :settings, "/notifications", gettext_noop("Notifications"), "hero-bell"}
     ]},
    {gettext_noop("Your lists"),
     [
       {:general, :settings, "/general", gettext_noop("General"), "hero-cog-6-tooth"},
       {:smart_lists, :settings, "/smart-lists", gettext_noop("Smart Lists"), "hero-list-bullet"},
       {:appearance, :settings, "/appearance", gettext_noop("Appearance"), "hero-paint-brush"}
     ]},
    {gettext_noop("Connections"),
     [
       {:agents, :agents, "/agents", gettext_noop("Agents"), "hero-sparkles"},
       {:calendar, :settings, "/calendar", gettext_noop("Calendar"), "hero-calendar"},
       {:import, :settings, "/import", gettext_noop("Import & Backup"), "hero-arrow-down-tray"}
     ]},
    {gettext_noop("More"),
     [
       {:blocked, :settings, "/blocked", gettext_noop("Blocked People"), "hero-no-symbol"},
       {:tip_jar, :settings, "/tip-jar", gettext_noop("Tip Jar"), "hero-heart"}
     ]},
    {gettext_noop("Admin"),
     [
       {:people, :people, "/people", gettext_noop("People"), "hero-users"},
       {:server, :people, "/people/server", gettext_noop("This Server"), "hero-server"}
     ]}
  ]

  @sections for {_, sections} <- @groups, {key, view, path, name, _} <- sections, do: {key, view, "/app/settings" <> path, name}

  @doc "The sections `SettingsLive` draws, as `{key, address}`: the router's routes."
  def routes, do: for({key, :settings, path, _} <- @sections, do: {key, path})

  def path(section), do: @sections |> List.keyfind(section, 0) |> elem(2)
  def name(section), do: @sections |> List.keyfind(section, 0) |> elem(3) |> translate()

  defp translate(text), do: Gettext.gettext(WxWeb.Gettext, text)

  @doc """
  The sections `user` (as the database has them now) has, for `page/1`: the tip jar only where it's
  on, people and the server only for an admin of a self-hosted server.
  """
  def nav(user) do
    admin = Wx.People.admin?(user)
    jar = Wx.TipJar.config()
    backup = if admin, do: Wx.LastBackup.state()

    for {heading, sections} <- @groups, sections = Enum.filter(sections, &here?(&1, admin, jar)), sections != [] do
      {heading && translate(heading), for({key, view, path, name, icon} <- sections, do: %{key: key, view: view, path: "/app/settings" <> path, name: translate(name), icon: icon, note: note(key, backup)})}
    end
  end

  def has?(nav, section), do: Enum.any?(nav, fn {_, sections} -> Enum.any?(sections, &(&1.key == section)) end)

  defp here?({_, :people, _, _, _}, admin, _), do: admin
  defp here?({:tip_jar, _, _, _, _}, _, jar), do: jar.enabled and jar.web != []
  defp here?(_, _, _), do: true

  defp note(:server, :never), do: gettext("No backup yet")
  defp note(:server, :old), do: gettext("The last backup is old")
  defp note(_, _), do: nil

  attr :id, :string, required: true
  attr :flash, :map, required: true
  attr :nav, :list, required: true, doc: "From nav/1."
  attr :view, :atom, required: true, doc: "The live view drawing this (:settings, :agents or :people): going to its other sections keeps the page."
  attr :section, :atom, required: true
  attr :screen, :string, default: "detail", doc: ~s("list" when the address names no section: a phone shows the sections.)
  attr :up, :string, default: nil, doc: "On a page inside the section: the address of the section's own page."
  slot :action, doc: "The section's main action, beside its name."
  slot :inner_block, required: true

  def page(assigns) do
    ~H"""
    <Layouts.flash_group flash={@flash} />
    <main class="wx-settings" id={@id} data-screen={@screen}>
      <.link navigate="/app" class="wx-back-link" id="back-to-lists">{gettext("← Back to your lists")}</.link>
      <h1>{gettext("Settings")}</h1>
      <div class="wx-sections">
        <nav class="wx-sections-nav" aria-label={gettext("Settings")}>
          <div :for={{heading, sections} <- @nav} class="wx-sections-group" role="group" aria-label={heading || gettext("You")}>
            <h2 :if={heading} aria-hidden="true">{heading}</h2>
            <.link :for={s <- sections} {if(s.view == @view, do: %{patch: s.path}, else: %{navigate: s.path})} id={"nav-" <> Atom.to_string(s.key)}
              class={["wx-section-link", s.key == @section && "wx-on"]} aria-current={s.key == @section && "page"}>
              <.icon name={s.icon} />
              <span>{s.name}<small :if={s.note} id={"nav-#{s.key}-note"}>{s.note}</small></span>
            </.link>
          </div>
          <%!-- Which commit this server runs (deploys pass it in; a local server has none). --%>
          <p :if={Wx.Build.commit()} class="wx-hint" id="server-commit">{gettext("Server version %{commit}", commit: Wx.Build.commit())}</p>
        </nav>
        <div class="wx-section" id={"section-" <> Atom.to_string(@section)}>
          <.link :if={@up} patch={@up} class="wx-back-link" id="back-to-section">← {name(@section)}</.link>
          <.link :if={!@up} navigate="/app/settings" class="wx-back-link wx-phone-back" id="back-to-settings">{gettext("← Settings")}</.link>
          <header :if={!@up}>
            <h2>{name(@section)}</h2>
            {render_slot(@action)}
          </header>
          {render_slot(@inner_block)}
        </div>
      </div>
    </main>
    """
  end

  attr :label, :string, required: true
  attr :for, :string, default: nil, doc: "The id of the control it names."
  attr :hint, :string, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  @doc "One setting: its name on the left, its control on the right."
  def setting(assigns) do
    ~H"""
    <div class="wx-setting" {@rest}>
      <div class="wx-setting-words"><label for={@for}>{@label}</label><small :if={@hint} id={@for && @for <> "-hint"}>{@hint}</small></div>
      {render_slot(@inner_block)}
    </div>
    """
  end
end
