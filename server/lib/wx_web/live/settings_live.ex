defmodule WxWeb.SettingsLive do
  @moduledoc """
  Settings on the web, all but Agents (`AgentsLive`), People and This Server (`PeopleLive`). Each
  section is an address (`WxWeb.SettingsPage`); `/app/settings` is the first one, Account.

  What isn't in the database (a new sign-in link, a new calendar link, what just happened) belongs
  to the section it's in, and goes when you leave it.
  """

  use WxWeb, :live_view
  alias Wx.Web
  alias WxWeb.SettingsPage

  @smart ~w(assigned starred today tomorrow agents all completed)
  # Imports from other apps are read into memory; a backup isn't (Wx.Backup).
  @max_import 500_000_000

  @impl true
  def mount(_params, _session, socket) do
    # Like the app page: anything of the user's that changes elsewhere reloads this one.
    if connected?(socket), do: Phoenix.PubSub.subscribe(Wx.PubSub, Wx.Api.Broadcast.topic(socket.assigns.current_user.id))

    {:ok,
     socket
     |> assign(epoch: 0, section: nil, device_id: Wx.Security.device_id(socket.assigns.token))
     |> forget()
     |> allow_upload(:wunderlist, accept: ~w(.json .csv .wxbackup .zip), max_entries: 20, max_file_size: Wx.Backup.max_upload())
     |> assign(import_source: "todoist")
     # The tip jar (docs/tip-jar.md); Stripe sends people back with ?thanks=1.
     |> assign(tip_jar: Wx.TipJar.config(), thanks: false)
     |> allow_upload(:picture, accept: ~w(.jpg .jpeg .png .heic .webp), max_entries: 1, max_file_size: Wx.Accounts.avatar_bytes(), external: &presign/2, auto_upload: true, progress: &progress/3)
     |> load()}
  end

  # What the section that was open showed only there.
  defp forget(socket), do: assign(socket, calendar_url: nil, message: nil, confirm_delete: nil, delete_problem: nil, delete_dev_code: nil, device: nil, device_problem: nil, email_note: nil, email_link: nil)

  defp load(socket) do
    user = Wx.Repo.get!(Wx.User, socket.assigns.current_user.id)
    settings = Map.new(Wx.Setting.allowed(), fn {key, _} -> {key, Web.setting(user, key, Wx.Setting.default(key))} end)
    # Never chose an appearance: an older dark theme stays dark.
    settings = Map.put(settings, "appearance", Web.setting(user, "appearance", Wx.Theme.default_appearance(settings["theme"])))
    # An older theme's name shows as the theme it became.
    settings = Map.update!(settings, "theme", &Wx.Theme.get(&1).name)
    assign(socket, user: user, settings: settings, has_calendar: Wx.McpUrls.has_calendar?(user),
      nav: SettingsPage.nav(user),
      emails: Wx.UserEmails.list(user), email_max: Wx.UserEmails.max(),
      devices: Wx.Security.devices(user), events: Wx.Security.events(user, 50), blocks: Wx.Blocks.list(user))
  end

  @impl true
  def handle_params(params, _uri, %{assigns: %{live_action: action}} = socket) do
    section = if action == :index, do: :account, else: action
    socket = load(socket)

    cond do
      # Stripe sends people back to /app/settings?thanks=1 (docs/tip-jar.md).
      action == :index and params["thanks"] == "1" and SettingsPage.has?(socket.assigns.nav, :tip_jar) ->
        {:noreply, push_patch(socket, to: SettingsPage.path(:tip_jar) <> "?thanks=1", replace: true)}

      not SettingsPage.has?(socket.assigns.nav, section) ->
        {:noreply, push_patch(socket, to: "/app/settings", replace: true)}

      true ->
        socket = if section == socket.assigns.section, do: socket, else: socket |> forget() |> drop_files()
        {:noreply, assign(socket, section: section, screen: if(action == :index, do: "list", else: "detail"), thanks: params["thanks"] == "1", page_title: "#{SettingsPage.name(section)} · Settings")}
    end
  end

  # Files chosen for an import that wasn't started.
  defp drop_files(socket), do: Enum.reduce(socket.assigns.uploads.wunderlist.entries, socket, &cancel_upload(&2, :wunderlist, &1.ref))

  @impl true
  def handle_info({:wx_change, _}, socket), do: {:noreply, socket |> load() |> drop_used_device()}
  def handle_info({:device_expired, link}, %{assigns: %{device: %{link: link}}} = socket), do: {:noreply, assign(socket, device: nil)}
  def handle_info(_, socket), do: {:noreply, socket}

  # The device signed in (it's in the list below now): the link and code did their work.
  defp drop_used_device(%{assigns: %{device: %{link: link}}} = socket) do
    if Wx.SignIn.link_live?(link |> String.split("/") |> List.last()), do: socket, else: assign(socket, device: nil)
  end

  defp drop_used_device(socket), do: socket

  defp put_setting(user, key, value) do
    case Wx.Repo.get_by(Wx.Setting, user_id: user.id, key: key) do
      nil -> Web.api(user, "POST", "settings", %{"id" => Web.new_id(), "key" => key, "value" => value})
      s -> Web.update(user, Wx.Setting, "settings", s.id, %{"value" => value})
    end
  end

  @impl true
  def handle_event("set", %{"key" => key, "value" => value}, socket) do
    user = socket.assigns.current_user

    # Choosing a theme keeps the font on screen (Wx.Theme.settings_to_choose).
    writes =
      if key == "theme",
        do: Wx.Theme.settings_to_choose(Web.setting(user, "theme", nil), Web.setting(user, "font", nil), value),
        else: [{key, value}]

    result = Enum.reduce_while(writes, {:ok, nil}, fn {k, v}, _ -> if match?({:error, _}, r = put_setting(user, k, v)), do: {:halt, r}, else: {:cont, r} end)

    # A failed write: redraw the controls (a new epoch) so a clicked value doesn't stick.
    socket = if match?({:error, _}, result), do: assign(socket, epoch: socket.assigns.epoch + 1), else: socket
    # A new language: the page opens again in it (a page's fixed words are drawn once, so they'd stay as they were).
    if key == "language" and not match?({:error, _}, result) do
      WxWeb.Locale.put(WxWeb.Locale.resolve_choice(value, socket.assigns[:browser_locale]))
      {:noreply, push_navigate(socket, to: WxWeb.SettingsPage.path(:general))}
    else
      {:noreply, socket |> assign(message: elem_message(result)) |> load()}
    end
  end

  def handle_event("rename", %{"name" => name}, socket) do
    # The current revision: the user row is bumped by every change to their lists.
    user = Wx.Repo.get!(Wx.User, socket.assigns.current_user.id)
    result = Web.api(user, "PUT", "users/#{user.id}", %{"revision" => user.revision, "name" => String.trim(name)})
    {:noreply, socket |> assign(message: elem_message(result, "Saved.")) |> load()}
  end

  # Blocked people (docs/features.md, Report and block): unblocking lets their invitations through again.
  def handle_event("unblock", %{"id" => id}, socket) do
    user = socket.assigns.current_user

    result =
      case Enum.find(socket.assigns.blocks, &(&1.id == id)) do
        nil -> {:error, gettext("That's gone.")}
        block -> Web.api(user, "DELETE", "blocks/#{id}", %{"revision" => block.revision})
      end

    {:noreply, socket |> assign(message: elem_message(result)) |> load()}
  end

  def handle_event("revoke_device", %{"id" => id}, socket) do
    Wx.Security.revoke_device(socket.assigns.current_user, id)
    {:noreply, load(socket)}
  end

  def handle_event("validate_import", params, socket), do: {:noreply, assign(socket, import_source: params["source"] || socket.assigns.import_source)}

  def handle_event("import", params, socket) do
    user = socket.assigns.current_user
    source = params["source"] || socket.assigns.import_source

    # A backup is restored straight from the uploaded file on disk (it can be
    # gigabytes); other imports are read into memory, so they stay smaller.
    first = List.first(socket.assigns.uploads.wunderlist.entries)

    files =
      consume_uploaded_entries(socket, :wunderlist, fn %{path: path}, entry ->
        cond do
          source == "wxnderlist" and entry.ref == first.ref -> {:ok, %{"name" => entry.client_name, "restored" => Wx.Backup.restore(user, path)}}
          source == "wxnderlist" -> {:ok, %{"name" => entry.client_name}}
          entry.client_size > @max_import -> {:ok, %{"name" => entry.client_name, "too_large" => true}}
          true -> {:ok, %{"name" => entry.client_name, "content" => File.read!(path)}}
        end
      end)

    result =
      cond do
        files == [] ->
          {:error, 422, %{message: gettext("Choose the exported file first.")}}

        source == "wxnderlist" ->
          case Enum.find_value(files, & &1["restored"]) do
            {:ok, counts} ->
              {:ok, %{restored: counts}}

            error ->
              error
          end

        Enum.any?(files, & &1["too_large"]) ->
          {:error, 413, %{message: gettext("Imports can be up to %{mb} MB.", mb: div(@max_import, 1_000_000))}}

        source == "wunderlist" ->
          case Jason.decode(hd(files)["content"]) do
            {:ok, backup} -> Wx.Api.Router.call("POST", "import/wunderlist", backup, user)
            _ -> {:error, 422, %{message: gettext("That isn't a JSON file.")}}
          end

        true ->
          Wx.Api.Router.call("POST", "import/#{source}", %{"files" => files}, user)
      end

    message =
      case result do
        {:ok, %{restored: r}} -> gettext("Restored %{lists} lists, %{tasks} to-dos, %{notes} notes, %{comments} comments and %{files} files.", lists: r[:lists] || 0, tasks: r[:tasks] || 0, notes: r[:notes] || 0, comments: r[:comments] || 0, files: r[:files] || 0) <> (r[:note] && " " <> r[:note] || "")
        {:ok, %{lists: l, tasks: t} = r} ->
          gettext("Imported %{lists} and %{tasks}.", lists: ngettext("%{count} list", "%{count} lists", l), tasks: ngettext("%{count} to-do", "%{count} to-dos", t)) <>
            if((r[:skipped] || 0) > 0, do: " " <> gettext("%{count} couldn't be added (there may be too many).", count: r.skipped), else: "")
        {:error, _, %{message: m}} -> m
        _ -> gettext("That import didn't work.")
      end

    {:noreply, assign(socket, message: message)}
  end

  def handle_event("calendar_url", _, socket) do
    {:ok, %{url: url}} = Wx.McpUrls.rotate_calendar(socket.assigns.current_user)
    {:noreply, socket |> assign(calendar_url: url) |> load()}
  end

  def handle_event("calendar_off", _, socket) do
    Wx.McpUrls.revoke_calendar(socket.assigns.current_user)
    {:noreply, socket |> assign(calendar_url: nil) |> load()}
  end

  # More emails (Wx.UserEmails): a link goes to the new address; opening it adds it.
  def handle_event("add_email", %{"email" => email}, socket) do
    user = socket.assigns.user

    case Wx.Api.Router.call("POST", "users/#{user.id}/emails", %{"email" => email}, user) do
      {:ok, %{email: address, link: link}} ->
        {:noreply, assign(socket, email_note: gettext("We sent a link to %{address}. Open it to add it to your account (it works for a day).", address: address), email_link: link)}

      {:error, _, %{message: message}} ->
        {:noreply, assign(socket, email_note: message, email_link: nil)}

      {:error, _, _} ->
        {:noreply, assign(socket, email_note: gettext("Couldn't add that email. Try again."), email_link: nil)}
    end
  end

  def handle_event("remove_email", %{"email" => email}, socket) do
    user = socket.assigns.user

    case Wx.Api.Router.call("DELETE", "users/#{user.id}/emails", %{"email" => email}, user) do
      {:ok, _} -> {:noreply, socket |> assign(email_note: "#{email} is off your account.", email_link: nil) |> load()}
      {:error, _, %{message: message}} -> {:noreply, assign(socket, email_note: message, email_link: nil)}
      {:error, _, _} -> {:noreply, assign(socket, email_note: gettext("Couldn't remove that email. Try again."), email_link: nil)}
    end
  end

  # Add a device: a link (as a QR code, and to copy) and a code, made when asked.
  def handle_event("add_device", _, socket) do
    # The same route the apps use (Wx.Api.Router, users/:id/sign_in_code).
    user = socket.assigns.user

    case Wx.Api.Router.request("POST", "users/#{user.id}/sign_in_code", %{}, user) do
      {:ok, %{code: code, link: link, minutes: minutes}} ->
        Process.send_after(self(), {:device_expired, link}, minutes * 60_000)
        {:noreply, assign(socket, device: %{code: code, link: link, qr: Wx.QRCode.svg(link)}, device_problem: nil)}

      {:error, _, %{message: message}} ->
        {:noreply, assign(socket, device: nil, device_problem: message)}
    end
  end

  # Deleting the account: email a code, then type it here (Wx.AccountDeletion).
  def handle_event("send_delete_code", _, socket) do
    case Wx.AccountDeletion.start(socket.assigns.user) do
      {:ok, %{code: code}} ->
        dev = Wx.SignIn.show_codes?() or not Wx.Mailer.on?()
        {:noreply, assign(socket, confirm_delete: :sent, delete_problem: nil, delete_dev_code: dev && code)}

      {:error, :rate_limited} ->
        {:noreply, assign(socket, delete_problem: gettext("Too many codes. Try again in an hour."))}

      {:error, {:invalid, message}} ->
        {:noreply, assign(socket, delete_problem: message)}
    end
  end

  def handle_event("delete_account", %{"code" => code}, socket) do
    case Wx.AccountDeletion.finish(socket.assigns.user, code) do
      :ok -> {:noreply, redirect(socket, to: "/sign_in")}
      {:error, {:wrong_code, left}} -> {:noreply, assign(socket, delete_problem: gettext("That code isn't right (%{left} tries left).", left: left))}
      {:error, :expired} -> {:noreply, assign(socket, confirm_delete: nil, delete_problem: gettext("That code has expired. Ask for a new one."))}
      {:error, _} -> {:noreply, assign(socket, delete_problem: gettext("Couldn't delete the account. Try again."))}
    end
  end

  def handle_event("validate_picture", _, socket), do: {:noreply, socket}

  defp elem_message(result, ok \\ nil)
  defp elem_message({:ok, _}, ok), do: ok
  defp elem_message({:error, m}, _), do: m

  # The picture goes straight to storage with a signed URL, then onto the profile.
  defp presign(entry, socket) do
    case Wx.Api.Router.request("POST", "users/#{socket.assigns.user.id}/avatar", %{"content_type" => entry.client_type, "byte_size" => entry.client_size}, socket.assigns.current_user) do
      {:ok, %{upload_url: url, key: key}} -> {:ok, %{uploader: "Storage", url: url, key: key}, socket}
      {:error, _, body} -> {:error, %{reason: body[:message] || gettext("That file couldn't be added.")}, assign(socket, message: body[:message])}
    end
  end

  defp progress(:picture, entry, socket) do
    if entry.done? do
      key = consume_uploaded_entry(socket, entry, fn %{key: key} -> {:ok, key} end)
      user = Wx.Repo.get!(Wx.User, socket.assigns.user.id)
      result = Web.api(user, "PUT", "users/#{user.id}", %{"revision" => user.revision, "avatar_key" => key})
      {:noreply, socket |> assign(message: elem_message(result, gettext("Picture updated."))) |> load()}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <SettingsPage.page id={"settings-#{@epoch}"} flash={@flash} nav={@nav} view={:settings} section={@section} screen={@screen}>
      <:action :if={@section == :devices and !@device}><button type="button" phx-click="add_device" class="wx-primary" id="add-device">{gettext("Add a Device")}</button></:action>
      <p :if={@message} class="wx-notice" role="status" id="settings-message">{@message}</p>
      {section(@section, assigns)}
    </SettingsPage.page>
    """
  end

  # ── The sections ─────────────────────────────────────────────────────────

  defp section(:account, assigns) do
    ~H"""
    <section id="profile">
      <h3>{gettext("Profile")}</h3>
      <form phx-change="validate_picture" id="picture-form" class="wx-row">
        <WxWeb.AppLive.avatar user={@user} size={56} />
        <label class="wx-button">{gettext("Change Picture…")} <.live_file_input upload={@uploads.picture} class="wx-hidden-input" /></label>
      </form>
      <form phx-submit="rename" class="wx-row" id="name-form">
        <label for="profile-name">{gettext("Name")}</label>
        <input id="profile-name" name="name" value={@user.name} autocomplete="name" />
        <button class="wx-primary">{gettext("Save Name")}</button>
      </form>
    </section>

    <section :if={@emails != []} id="emails">
      <h3>{gettext("Emails")}</h3>
      <p class="wx-quiet">{gettext("Sign in and get invitations with any of them. We write to the main one.")}</p>
      <div :for={e <- @emails} class="wx-setting">
        <span class="wx-setting-words"><bdi>{e.email}</bdi><small :if={e.main}>{gettext("Main")}</small></span>
        <button :if={length(@emails) > 1} type="button" phx-click="remove_email" phx-value-email={e.email} aria-label={gettext("Remove %{email}", email: e.email)}>{gettext("Remove")}</button>
      </div>
      <form :if={length(@emails) < @email_max} phx-submit="add_email" class="wx-row">
        <input name="email" type="email" placeholder={gettext("another@example.com")} aria-label={gettext("Another email")} autocomplete="email" required class="wx-grow" />
        <button>{gettext("Add Email")}</button>
      </form>
      <p :if={@email_note} role="status" id="email-note">{@email_note}</p>
      <p :if={@email_link}>{gettext("This server doesn't send email:")} <a href={@email_link} class="wx-link">{gettext("open the link here")}</a>.</p>
    </section>

    <section id="sign-out">
      <SettingsPage.setting label={gettext("Sign out")} hint={gettext("On this browser only.")}>
        <.link href="/sign_out" method="delete" class="wx-button">{gettext("Sign Out")}</.link>
      </SettingsPage.setting>
    </section>

    <section id="delete">
      <h3>{gettext("Delete account")}</h3>
      <p>{gettext("Your lists, to-dos and files are deleted. A list you share goes to whoever has been on it longest. This can't be undone.")}</p>
      <p class="wx-quiet">{gettext("To keep a copy,")} <.link patch={SettingsPage.path(:import)} class="wx-link">{gettext("download a backup")}</.link> {gettext("first. We email you a code, so nobody else can do this.")}</p>
      <div :if={@confirm_delete != :sent}><button type="button" phx-click="send_delete_code" class="wx-link-danger" id="send-delete-code">{gettext("Delete Account…")}</button></div>
      <form :if={@confirm_delete == :sent} phx-submit="delete_account" class="wx-row" id="delete-account">
        <label for="delete-code">{gettext("Code sent to %{email}", email: @user.email)}</label>
        <input id="delete-code" name="code" inputmode="numeric" autocomplete="one-time-code" value={@delete_dev_code} required phx-mounted={JS.focus()} />
        <button class="wx-danger">{gettext("Delete Account")}</button>
      </form>
      <p :if={@delete_dev_code} class="wx-quiet">{gettext("This server doesn't email codes. Yours is %{delete_dev_code}.", delete_dev_code: @delete_dev_code)}</p>
      <p :if={@delete_problem} class="wx-error" role="alert">{@delete_problem}</p>
    </section>
    """
  end

  defp section(:devices, assigns) do
    ~H"""
    <p :if={@device_problem} class="wx-error" role="alert" id="add-device-problem">{@device_problem}</p>
    <section :if={@device} id="device-link">
      <h3>{gettext("Add a device")}</h3>
      <p>{gettext("Scan this with your phone's camera.")}</p>
      <%!-- Made by Wx.QRCode from our own link: safe unescaped. --%>
      <div class="wx-qr" role="img" aria-label={gettext("QR code of the sign-in link")}>{Phoenix.HTML.raw(@device.qr)}</div>
      <label for="device-link-value">{gettext("Or open this link on the other device")}</label>
      <div class="wx-row">
        <input id="device-link-value" readonly value={@device.link} class="wx-grow" onclick="this.select()" />
        <button type="button" phx-click={JS.dispatch("wx:copy", to: "#device-link-value")}>{gettext("Copy Link")}</button>
      </div>
      <p>{gettext("Or sign in there with %{email} and the code", email: @user.email)} <strong id="device-code-value">{@device.code}</strong></p>
      <p class="wx-quiet">{gettext("It signs in as you, so don't send it to anyone. It works once, for 15 minutes.")}</p>
      <div><button type="button" phx-click="add_device" id="add-device">{gettext("Make a New Link")}</button></div>
    </section>

    <section id="devices">
      <h3>{gettext("Signed in")}</h3>
      <p class="wx-quiet">{gettext("Sign out any you don't know. One you don't use for 90 days is signed out.")}</p>
      <div :for={d <- Enum.sort_by(@devices, &(&1.id != @device_id))} class="wx-setting" id={"device-" <> d.id}>
        <span class="wx-setting-words"><bdi>{d.name}</bdi><small><strong :if={d.id == @device_id} class="wx-here" id="this-device">{gettext("This browser")}</strong> {used(d)}</small></span>
        <button phx-click="revoke_device" phx-value-id={d.id} aria-label={gettext("Sign out %{name}", name: d.name)}
          data-confirm={if d.id == @device_id, do: gettext("Sign out of this browser?"), else: gettext("Sign out %{name}? It stops syncing right away.", name: d.name)}>{gettext("Sign Out")}</button>
      </div>
    </section>

    <section id="activity">
      <h3>{gettext("Recent activity")}</h3>
      <div :for={e <- @events} class="wx-row"><span class="wx-quiet wx-when">{WxWeb.DateText.strftime(e.created_at, "%b %-d %H:%M")}</span><span class="wx-grow">{Wx.Security.describe(e)}</span></div>
      <p :if={@events == []} class="wx-quiet">{gettext("Nothing yet.")}</p>
    </section>
    """
  end

  defp section(:smart_lists, assigns) do
    ~H"""
    <section>
      <p class="wx-quiet">{gettext("Which ones show beside your lists.")}</p>
      <.choice :for={kind <- smart()} key={"smart_list.#{kind}"} label={Web.smart_title(kind)} options={[{gettext("Show"), "show"}, {gettext("When not empty"), "auto"}, {gettext("Hide"), "hide"}]} settings={@settings} />
    </section>
    """
  end

  defp section(:notifications, assigns) do
    ~H"""
    <section>
      <.switch key="email_notifications" label={gettext("Email me when I'm away")} hint={gettext("When none of your devices is open.")} settings={@settings} />
    </section>
    <section>
      <h3>{gettext("Tell me about")}</h3>
      <p class="wx-quiet">{gettext("In emails, and in notifications on your iPhone, iPad and Mac.")}</p>
      <.switch key="notify_reminders" label={gettext("Reminders")} settings={@settings} />
      <.switch key="notify_comments" label={gettext("Comments and mentions")} settings={@settings} />
      <.switch key="notify_activity" label={gettext("Activity in shared lists")} settings={@settings} />
    </section>
    """
  end

  defp section(:general, assigns) do
    ~H"""
    <section>
      <.choice key="new_todo_position" label={gettext("New to-dos go")} options={[{gettext("At the top"), "top"}, {gettext("At the bottom"), "bottom"}]} settings={@settings} />
      <.switch key="smart_dates" label={gettext("Read dates from new to-dos")} hint={gettext("“Call Ben tomorrow” is due tomorrow.")} settings={@settings} />
      <.choice key="language" label={gettext("Language")} hint={gettext("The language of the texts, on all your devices.")} options={[{gettext("System"), "system"}, {"English", "en"}, {"Deutsch", "de"}]} settings={@settings} />
      <.choice key="start_week" label={gettext("Start the week on")} options={[{gettext("Monday"), "monday"}, {gettext("Sunday"), "sunday"}, {gettext("Saturday"), "saturday"}]} settings={@settings} />
      <.choice key="badge" label={gettext("App badge")} hint={gettext("The number on the app's icon, on your iPhone, iPad and Mac.")} options={[{gettext("Overdue and today"), "overdue_today"}, {gettext("Inbox"), "inbox"}, {gettext("Off"), "off"}]} settings={@settings} />
    </section>
    """
  end

  defp section(:appearance, assigns) do
    ~H"""
    <section>
      <.choice key="appearance" label={gettext("Appearance")} options={[{gettext("System"), "system"}, {gettext("Light"), "light"}, {gettext("Dark"), "dark"}]} settings={@settings} />
      <.choice key="theme" label={gettext("Theme")} hint={gettext("Only you see it, on all your devices.")} options={Enum.map(Wx.Theme.names(), &{&1, &1})} settings={@settings} />
      <.choice key="font" label={gettext("Font")} options={[{gettext("The theme's"), "theme"}, {gettext("Rounded"), "rounded"}, {gettext("Serif"), "serif"}, {gettext("Mono"), "mono"}, {gettext("Grotesk"), "grotesk"}]} settings={@settings} />
      <.switch key="sounds" label={gettext("Sounds")} settings={@settings} />
    </section>
    """
  end

  defp section(:calendar, assigns) do
    ~H"""
    <section id="calendar">
      <p>{gettext("See to-dos with due dates in Calendar, Google Calendar or Outlook.")}</p>
      <div :if={@calendar_url} class="wx-created-url">
        <label for="calendar-url">{gettext("Your calendar link")}</label>
        <div class="wx-row">
          <input id="calendar-url" readonly value={@calendar_url} class="wx-grow" onclick="this.select()" />
          <button type="button" phx-click={JS.dispatch("wx:copy", to: "#calendar-url")}>{gettext("Copy Link")}</button>
          <a href={String.replace_prefix(@calendar_url, URI.parse(@calendar_url).scheme <> "://", "webcal://")} class="wx-button wx-primary">{gettext("Subscribe")}</a>
        </div>
        <p>{gettext("Shown only now. Anyone with the link can see those to-dos.")}</p>
      </div>
      <div :if={!@has_calendar}><button type="button" phx-click="calendar_url" class="wx-primary" id="calendar-make">{gettext("Make a Calendar Link")}</button></div>
      <SettingsPage.setting :if={@has_calendar} label={gettext("Your calendar link is on")} hint={gettext("A new link turns the old one off.")} id="calendar-on">
        <button type="button" phx-click="calendar_url" id="calendar-make">{gettext("Make a New Link")}</button>
        <button type="button" phx-click="calendar_off" class="wx-link-danger" id="calendar-off">{gettext("Turn Off")}</button>
      </SettingsPage.setting>
    </section>
    """
  end

  defp section(:import, assigns) do
    ~H"""
    <section id="import">
      <h3>{gettext("Import")}</h3>
      <p class="wx-quiet">{gettext("Bring in lists from another app, or a backup. Importing twice makes two copies. For Apple Reminders, use the Mac app.")}</p>
      <form phx-submit="import" phx-change="validate_import" id="import-form" class="wx-import">
        <label for="import-source">{gettext("From")}</label>
        <select name="source" id="import-source">
          <option :for={{v, l} <- [{"wxnderlist", gettext("Wxnderlist backup (.wxbackup)")}, {"todoist", gettext("Todoist (CSV, one per project)")}, {"ticktick", gettext("TickTick backup (CSV)")}, {"things", gettext("Things (JSON)")}, {"wunderlist", gettext("Wunderlist backup (JSON)")}]} value={v} selected={v == @import_source}>{l}</option>
        </select>
        <label for={@uploads.wunderlist.ref}>{gettext("File")}</label>
        <.live_file_input upload={@uploads.wunderlist} />
        <button class="wx-primary">{gettext("Import")}</button>
      </form>
    </section>

    <section id="backup">
      <h3>{gettext("Backup")}</h3>
      <SettingsPage.setting label={gettext("Everything, files included")} hint={gettext("Import it on any Wxnderlist server. Lists others shared with you become yours there.")}>
        <a href="/export.wxbackup" class="wx-button">{gettext("Download a Backup")}</a>
      </SettingsPage.setting>
      <SettingsPage.setting label={gettext("A JSON file")} hint={gettext("For another program to read. It can't be imported here.")}>
        <a href="/export.json" class="wx-button">{gettext("Export")}</a>
      </SettingsPage.setting>
    </section>
    """
  end

  defp section(:blocked, assigns) do
    ~H"""
    <section id="blocked">
      <p class="wx-quiet">{gettext("People you block can't invite you to lists or shared folders. They aren't told.")}</p>
      <p :if={@blocks == []} id="blocked-none">{gettext("You haven't blocked anyone.")}</p>
      <div :for={b <- @blocks} class="wx-setting" id={"block-#{b.id}"}>
        <span class="wx-setting-words"><bdi>{b.blocked_name || gettext("Someone you blocked")}</bdi><small :if={b.blocked_email}>{b.blocked_email}</small></span>
        <button type="button" phx-click="unblock" phx-value-id={b.id} id={"unblock-#{b.id}"} aria-label={gettext("Unblock %{blocked_name}", blocked_name: b.blocked_name)}>{gettext("Unblock")}</button>
      </div>
    </section>
    """
  end

  defp section(:tip_jar, assigns) do
    ~H"""
    <section id="tip-jar">
      <p :if={@thanks} class="wx-thanks" role="status">{gettext("Thank you! That means a lot.")}</p>
      <p>{gettext("Wxnderlist is free, with no ads. If it helps you, you can leave a tip. It unlocks nothing: everything stays free for everyone.")}</p>
      <p class="wx-row wx-tips">
        <a :for={t <- @tip_jar.web} href={t.url} target="_blank" rel="noopener" class="wx-button">{t.symbol} {t.label} · ${t.usd}</a>
      </p>
      <p class="wx-quiet">{gettext("You pay on Stripe's page; we never see your card.")}</p>
    </section>
    """
  end

  defp smart, do: @smart

  defp used(%{last_used_at: nil, created_at: at}), do: gettext("Signed in ") <> day(at)
  defp used(%{last_used_at: at}), do: gettext("Last used ") <> day(at)
  defp day(at), do: if(DateTime.to_date(at) == Date.utc_today(), do: gettext("today"), else: WxWeb.DateText.strftime(at, "%b %-d"))

  attr :key, :string, required: true
  attr :label, :string, required: true
  attr :hint, :string, default: nil
  attr :options, :list, required: true
  attr :settings, :map, required: true

  defp choice(assigns) do
    ~H"""
    <form phx-change="set" id={"set-" <> @key}>
      <input type="hidden" name="key" value={@key} />
      <SettingsPage.setting label={@label} for={"setting-" <> @key} hint={@hint}>
        <select name="value" id={"setting-" <> @key} aria-describedby={@hint && "setting-#{@key}-hint"}>
          <option :for={{label, value} <- @options} value={value} selected={@settings[@key] == value}>{label}</option>
        </select>
      </SettingsPage.setting>
    </form>
    """
  end

  attr :key, :string, required: true
  attr :label, :string, required: true
  attr :hint, :string, default: nil
  attr :settings, :map, required: true

  defp switch(assigns) do
    ~H"""
    <form phx-change="set" id={"set-" <> @key}>
      <input type="hidden" name="key" value={@key} />
      <input type="hidden" name="value" value="false" />
      <SettingsPage.setting label={@label} for={"setting-" <> @key} hint={@hint}>
        <input type="checkbox" role="switch" class="wx-switch" name="value" value="true" id={"setting-" <> @key} checked={@settings[@key] == "true"} aria-describedby={@hint && "setting-#{@key}-hint"} />
      </SettingsPage.setting>
    </form>
    """
  end
end
