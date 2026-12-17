defmodule WxWeb.AgentsLive do
  @moduledoc """
  Settings ▸ Agents: everything that works in your lists for you. The section lists "Acting as you"
  (apps signed in as you: Claude, ChatGPT…) and "Agents" (the agents you own), with Add Agent; each
  has its own page. The same on the Mac and iPhone
  (docs/your-claude.md). Nothing here uses an alert or a modal: what's shown once (a token, a
  secret link) stays until you leave, confirmations are buttons in place, errors are words under
  the control that failed.
  """
  use WxWeb, :live_view
  alias Wx.MCP.OAuth
  alias WxWeb.SettingsPage

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Wx.PubSub, Wx.Api.Broadcast.topic(socket.assigns.current_user.id))

    {:ok,
     socket
     |> assign(shown: %{}, confirm: nil, errors: %{}, kind: nil, origin: WxWeb.Endpoint.url(), epoch: 0)
     |> assign(page_title: gettext("Agents · Settings"))
     |> load()}
  end

  defp load(socket) do
    user = socket.assigns.current_user
    agents = Enum.map(Wx.Agents.list(user), &Wx.Agents.json(&1, socket.assigns.origin))
    places = Map.new(OAuth.agents_with_access(user), &{&1.id, &1})
    connections = OAuth.connections(user)

    assign(socket,
      nav: SettingsPage.nav(Wx.Repo.get!(Wx.User, user.id)),
      agents: agents,
      places: places,
      apps: Enum.filter(connections, &(&1.mode == "self")),
      agent_connections: Enum.group_by(Enum.reject(connections, &(&1.mode == "self")), & &1.actor_id),
      folders: OAuth.folders(user)
    )
  end

  # /app/settings/agents/<agent id>, …/apps/<connection id>, …/new; with neither, or one that's gone, the list.
  @impl true
  def handle_params(params, uri, socket) do
    %URI{scheme: scheme, host: host, port: port} = URI.parse(uri)
    socket = socket |> assign(origin: Wx.Agents.server_address(URI.to_string(%URI{scheme: scheme, host: host, port: port}))) |> load()

    selected =
      case {socket.assigns.live_action, params} do
        {:agent, %{"agent" => id}} -> {:agent, id}
        {:app, %{"app" => id}} -> {:app, id}
        {action, _} -> action
      end

    {:noreply, socket |> assign(selected: selected, confirm: nil) |> drop_gone()}
  end

  defp drop_gone(socket) do
    here? =
      case socket.assigns.selected do
        {:agent, id} -> Enum.any?(socket.assigns.agents, &(&1.id == id))
        {:app, id} -> Enum.any?(socket.assigns.apps, &(&1.id == id))
        _ -> true
      end

    if here?, do: socket, else: assign(socket, selected: :index)
  end

  # Something deleted elsewhere: show what's there now.
  @impl true
  def handle_info({:wx_change, _}, socket), do: {:noreply, socket |> load() |> drop_gone()}
  def handle_info(_, socket), do: {:noreply, socket}

  # ── Add agent ────────────────────────────────────────────────────────────

  @impl true
  def handle_event("add_kind", %{"kind" => kind}, socket) when kind in ~w(self agent),
    do: {:noreply, assign(socket, kind: kind)}

  def handle_event("make_agent", %{"name" => name} = params, socket) do
    user = socket.assigns.current_user

    case Wx.Agents.create_identity(user, name, nil) do
      {:ok, agent} ->
        folders = Enum.filter(List.wrap(params["folders"]), fn id -> Enum.any?(socket.assigns.folders, &(&1.id == id)) end)
        for folder <- folders, do: Wx.Repo.transaction(fn -> Wx.Folders.add_agent_in_transaction(user, agent.id, folder) end)
        {:noreply, socket |> assign(kind: nil) |> error(:add, nil) |> shown(agent.id, :setup, true) |> push_patch(to: "/app/settings/agents/#{agent.id}")}

      {:error, {:invalid, message}} ->
        {:noreply, error(socket, :add, message)}

      _ ->
        {:noreply, error(socket, :add, gettext("Couldn't make it. Try again."))}
    end
  end

  # ── An app acting as you ─────────────────────────────────────────────────

  def handle_event("app_write", %{"app" => id, "write" => "no"}, socket) do
    case OAuth.remove_permission(socket.assigns.current_user, id, "wx:write") do
      :ok -> {:noreply, socket |> error({:app, id}, nil) |> load()}
      _ -> {:noreply, socket |> error({:app, id}, gettext("Couldn't change it. Try again.")) |> load()}
    end
  end

  def handle_event("app_write", _, socket), do: {:noreply, socket}

  def handle_event("disconnect", %{"id" => id} = params, socket) do
    if params["confirmed"] == "true" do
      OAuth.disconnect(socket.assigns.current_user, id)
      socket = socket |> assign(confirm: nil) |> load()
      {:noreply, if(socket.assigns.selected == {:app, id}, do: push_patch(socket, to: "/app/settings/agents"), else: socket)}
    else
      {:noreply, assign(socket, confirm: {:disconnect, id})}
    end
  end

  def handle_event("cancel", _, socket), do: {:noreply, assign(socket, confirm: nil)}

  # ── An agent ─────────────────────────────────────────────────────────────

  def handle_event("rename_agent", %{"agent" => id, "name" => name}, socket) do
    user = socket.assigns.current_user

    with {:ok, agent} <- Wx.Agents.owned(user, id),
         {:ok, _} <- Wx.Api.Router.call("PUT", "users/#{id}", %{"name" => name, "revision" => agent.revision}, user) do
      {:noreply, socket |> error({id, :name}, nil) |> load()}
    else
      {:error, _, %{message: m}} -> {:noreply, socket |> error({id, :name}, m) |> redraw()}
      _ -> {:noreply, socket |> error({id, :name}, gettext("Couldn't rename it. Try again.")) |> redraw()}
    end
  end

  def handle_event("agent_pickup", %{"agent" => id, "pickup_from" => from}, socket) do
    socket =
      case Wx.Agents.update(socket.assigns.current_user, id, %{"pickup_from" => from}) do
        {:ok, _} -> error(socket, {id, :pickup}, nil)
        _ -> socket |> error({id, :pickup}, gettext("Couldn't change it. Try again.")) |> redraw()
      end

    {:noreply, load(socket)}
  end

  def handle_event("agent_color", %{"agent" => id, "agent_color" => color}, socket) do
    socket =
      case Wx.Agents.update(socket.assigns.current_user, id, %{"agent_color" => color}) do
        {:ok, _} -> error(socket, {id, :color}, nil)
        _ -> socket |> error({id, :color}, gettext("Couldn't change it. Try again.")) |> redraw()
      end

    {:noreply, load(socket)}
  end

  # A folder's checkbox: ticked adds the agent to it, unticked takes it out.
  def handle_event("agent_folder", %{"agent" => id, "folder" => folder} = params, socket) do
    user = socket.assigns.current_user

    socket =
      with {:ok, _} <- Wx.Agents.owned(user, id),
           true <- Enum.any?(socket.assigns.folders, &(&1.id == folder)),
           {:ok, _} <- if(params["on"] == "true", do: join_folder(user, id, folder), else: leave_folder(user, id, folder)) do
        Wx.Api.Broadcast.user_changed(user.id)
        error(socket, {id, :folder}, nil)
      else
        _ -> error(socket, {id, :folder}, gettext("Couldn't change that. Try again."))
      end

    {:noreply, socket |> redraw() |> load()}
  end

  def handle_event("toggle", %{"id" => id, "what" => "setup"}, socket) do
    {:noreply, shown(socket, id, :setup, !get_in(socket.assigns.shown, [id, :setup]))}
  end

  def handle_event("agent_token", %{"id" => id}, socket) do
    case Wx.Agents.token(socket.assigns.current_user, id, socket.assigns.origin) do
      {:ok, %{token: token}} -> {:noreply, socket |> shown(id, :token, token) |> error({id, :token}, nil)}
      _ -> {:noreply, error(socket, {id, :token}, gettext("Couldn't make a token. Try again."))}
    end
  end

  def handle_event("agent_sign_out", %{"id" => id, "sign-in" => sign_in}, socket) do
    case Wx.Agents.sign_out(socket.assigns.current_user, id, sign_in) do
      :ok -> {:noreply, socket |> error({id, :sign_in}, nil) |> load()}
      _ -> {:noreply, socket |> error({id, :sign_in}, gettext("Couldn't sign it out. Try again.")) |> load()}
    end
  end

  def handle_event("agent_disconnect", %{"id" => id, "connection" => connection}, socket) do
    OAuth.disconnect(socket.assigns.current_user, connection)
    {:noreply, socket |> error({id, :sign_in}, nil) |> load()}
  end

  def handle_event("delete_agent", %{"id" => id} = params, socket) do
    if params["confirmed"] != "true" do
      {:noreply, assign(socket, confirm: {:delete, id})}
    else
      case Wx.Agents.delete(socket.assigns.current_user, id) do
        :ok -> {:noreply, socket |> assign(confirm: nil, shown: Map.delete(socket.assigns.shown, id)) |> load() |> push_patch(to: "/app/settings/agents")}
        _ -> {:noreply, socket |> assign(confirm: nil) |> error({id, :delete}, gettext("Couldn't delete it. Try again."))}
      end
    end
  end

  defp shown(socket, id, key, value), do: assign(socket, shown: Map.update(socket.assigns.shown, id, %{key => value}, &Map.put(&1, key, value)))
  defp error(socket, key, nil), do: assign(socket, errors: Map.delete(socket.assigns.errors, key))
  defp error(socket, key, message), do: assign(socket, errors: Map.put(socket.assigns.errors, key, message))
  # A refused change: the fields go back to what's stored.
  defp redraw(socket), do: assign(socket, epoch: socket.assigns.epoch + 1)

  defp join_folder(user, agent_id, folder), do: Wx.Repo.transaction(fn -> Wx.Folders.add_agent_in_transaction(user, agent_id, folder) end)

  defp leave_folder(user, agent_id, folder) do
    import Ecto.Query

    case Wx.Repo.one(from m in Wx.FolderMembership, where: m.user_id == ^agent_id and m.shared_folder_id == ^folder and is_nil(m.deleted_at)) do
      nil -> {:ok, :gone}
      m -> Wx.Folders.delete_membership(user, m.id, %{"revision" => m.revision})
    end
  end

  # "used 11:54" today, "used Dec 10" before (as on the Mac and the iPhone).
  defp used(nil), do: "not used yet"

  defp used(at) do
    if DateTime.to_date(at) == Date.utc_today(), do: "used " <> WxWeb.DateText.strftime(at, "%H:%M"), else: "used " <> Calendar.strftime(at, "%b %-d")
  end

  # Under an agent's name: where it works.
  defp where_line(agent, places) do
    case places[agent.id] do
      %{folders: f, lists: l} when f != [] or l != [] -> gettext("In ") <> Enum.map_join(f ++ l, ", ", & &1.title)
      %{hidden: n} when n > 0 -> gettext("In %{n} lists", n: n)
      _ -> gettext("No lists yet")
    end
  end

  defp in_folder?(agent, places, folder), do: Enum.any?((places[agent.id] || %{folders: []}).folders, &(&1.id == folder))
  defp lists_only(agent, places), do: (places[agent.id] || %{lists: []}).lists

  @impl true
  def render(assigns) do
    ~H"""
    <SettingsPage.page id={"agents-page-#{@epoch}"} flash={@flash} nav={@nav} view={:agents} section={:agents} up={@selected != :index && SettingsPage.path(:agents)}>
      <:action><.link patch="/app/settings/agents/new" id="nav-add" class="wx-button wx-primary">{gettext("Add Agent")}</.link></:action>
      <%= case @selected do %>
        <% :index -> %>
          <section id="agents-list">
            <h3>{gettext("Acting as you")}</h3>
            <p class="wx-quiet">{gettext("Apps signed in as you, like Claude or ChatGPT.")}</p>
            <p :if={@apps == []} id="no-apps">{gettext("Nothing acts as you.")}</p>
            <.link :for={c <- @apps} patch={"/app/settings/agents/apps/#{c.id}"} id={"nav-app-" <> c.id} class="wx-agents-item">
              <span class="wx-agent-icon wx-app-icon">{String.first(c.name) |> String.upcase()}</span>
              <span><bdi>{c.name}</bdi><small>{used(c.last_used_at)}</small></span>
            </.link>
          </section>
          <section>
            <h3>{gettext("Agents")}</h3>
            <p class="wx-quiet">{gettext("Members with their own name. People can mention them and send them work.")}</p>
            <p :if={@agents == []} id="no-agents">{gettext("No agents yet.")}</p>
            <.link :for={a <- @agents} patch={"/app/settings/agents/#{a.id}"} id={"nav-agent-" <> a.id} class="wx-agents-item">
              <WxWeb.AppLive.avatar user={a} size={28} />
              <span><bdi>{a.name}</bdi><small>{where_line(a, @places)}</small></span>
            </.link>
          </section>
        <% :new -> %>
          <%!-- Add holds its own two choice cards: no panel around them (a card in a card). --%>
          <section class="wx-agents-detail wx-agents-plain" id="agents-detail"><.add kind={@kind} errors={@errors} folders={@folders} /></section>
        <% {:app, id} -> %>
          <section class="wx-agents-detail" id="agents-detail"><.app app={Enum.find(@apps, &(&1.id == id))} confirm={@confirm} errors={@errors} /></section>
        <% {:agent, id} -> %>
          <section class="wx-agents-detail" id="agents-detail">
            <.agent agent={Enum.find(@agents, &(&1.id == id))} places={@places} folders={@folders} connections={@agent_connections[id] || []}
              shown={@shown[id] || %{}} confirm={@confirm} errors={@errors} />
          </section>
      <% end %>
    </SettingsPage.page>
    """
  end

  defp add(assigns) do
    ~H"""
    <div id="add-agent">
      <h2 class="wx-agents-title">{gettext("Add an agent")}</h2>
      <div class="wx-choice-cards">
        <button type="button" phx-click="add_kind" phx-value-kind="self" id="add-self" class={["wx-choice-card", @kind == "self" && "wx-on"]} aria-pressed={to_string(@kind == "self")}>
          <strong>{gettext("Acts as you")}</strong>
          <small>{gettext("It sees what you see. What it sends is from you, and says “via” its name.")}</small>
        </button>
        <button type="button" phx-click="add_kind" phx-value-kind="agent" id="add-agent-kind" class={["wx-choice-card", @kind == "agent" && "wx-on"]} aria-pressed={to_string(@kind == "agent")}>
          <strong>{gettext("An agent")}</strong>
          <small>{gettext("A member with its own name. People can mention it and send it work.")}</small>
        </button>
      </div>
      <div :if={@kind == "self"} id="add-self-steps">
        <p>{gettext("Add Wxnderlist to the app with this address, and choose “As me” when it asks.")}</p>
        <div class="wx-row">
          <input readonly value={OAuth.resource()} id="mcp-url" class="wx-grow" onclick="this.select()" />
          <button type="button" phx-click={JS.dispatch("wx:copy", to: "#mcp-url")}>{gettext("Copy Address")}</button>
        </div>
        <p><a href="https://claude.ai/plugins" target="_blank" rel="noopener" id="open-claude">{gettext("Open Claude’s Connectors")}</a> <span class="wx-quiet">{gettext("Add, then Add custom connector, and paste the address.")}</span></p>
        <p><a href="https://chatgpt.com/plugins" target="_blank" rel="noopener" id="open-chatgpt">{gettext("Open ChatGPT’s Plugins")}</a> <span class="wx-quiet">{gettext("Add, then Add custom MCP server.")}</span></p>
      </div>
      <form :if={@kind == "agent"} phx-submit="make_agent" id="add-agent-form">
        <input name="name" maxlength="96" required autofocus placeholder={gettext("Name (like Claude)")} aria-label={gettext("Name")} class="wx-agent-new-name" />
        <label :for={f <- @folders} class="wx-check"><input type="checkbox" name="folders[]" value={f.id} /> {f.title}</label>
        <p :if={@errors[:add]} class="wx-error" id="agent-add-error">{@errors[:add]}</p>
        <button class="wx-primary">{gettext("Make Agent")}</button>
      </form>
    </div>
    """
  end

  defp app(assigns) do
    ~H"""
    <div id={"app-" <> @app.id} class="wx-agent">
      <div class="wx-row">
        <span class="wx-agent-icon wx-app-icon wx-big">{String.first(@app.name) |> String.upcase()}</span>
        <span class="wx-grow"><strong><bdi>{@app.name}</bdi></strong><br /><span class="wx-quiet">{used(@app.last_used_at)}</span></span>
        <button :if={@confirm != {:disconnect, @app.id}} phx-click="disconnect" phx-value-id={@app.id} class="wx-link-danger" id={"disconnect-" <> @app.id}>{gettext("Disconnect")}</button>
      </div>
      <div :if={@confirm == {:disconnect, @app.id}} class="wx-row wx-confirm" id={"confirm-disconnect-" <> @app.id}>
        <span class="wx-grow">{gettext("Disconnect %{name}? It stops working until you connect it again.", name: @app.name)}</span>
        <button phx-click="cancel">{gettext("Cancel")}</button>
        <button phx-click="disconnect" phx-value-id={@app.id} phx-value-confirmed="true" class="wx-danger">{gettext("Disconnect")}</button>
      </div>
      <form phx-change="app_write" id={"app-write-" <> @app.id} class="wx-segmented">
        <input type="hidden" name="app" value={@app.id} />
        <label><input type="radio" name="write" value="no" checked={"wx:write" not in @app.scopes} /> <span>{gettext("Read only")}</span></label>
        <label title={"wx:write" not in @app.scopes && gettext("Connect it again from the app to let it write")}><input type="radio" name="write" value="yes" checked={"wx:write" in @app.scopes} disabled={"wx:write" not in @app.scopes} /> <span>{gettext("Read and write")}</span></label>
      </form>
      <p :if={@errors[{:app, @app.id}]} class="wx-error">{@errors[{:app, @app.id}]}</p>
    </div>
    """
  end

  defp agent(assigns) do
    ~H"""
    <div class="wx-agent" id={"agent-" <> @agent.id}>
      <div class="wx-row wx-agent-head">
        <WxWeb.AppLive.avatar user={@agent} size={48} />
        <div class="wx-grow">
          <form phx-submit="rename_agent">
            <input type="hidden" name="agent" value={@agent.id} />
            <input name="name" value={@agent.name} aria-label={gettext("Name")} maxlength="96" class="wx-agent-name" onblur="this.form.requestSubmit()" />
          </form>
          <form phx-change="agent_pickup">
            <input type="hidden" name="agent" value={@agent.id} />
            <select name="pickup_from" id={"pickup-" <> @agent.id} aria-label={gettext("Takes work from")}>
              <option value="owner" selected={@agent.pickup_from != "anyone"}>{gettext("Takes work from you")}</option>
              <option value="anyone" selected={@agent.pickup_from == "anyone"}>{gettext("Takes work from anyone in its lists")}</option>
            </select>
          </form>
        </div>
      </div>
      <p :if={@errors[{@agent.id, :name}]} class="wx-error">{@errors[{@agent.id, :name}]}</p>
      <p :if={@errors[{@agent.id, :pickup}]} class="wx-error">{@errors[{@agent.id, :pickup}]}</p>

      <%!-- Its colour: everyone sharing a list with it sees its hexagon in it (Wx.AgentColors). The chosen one has eyes. --%>
      <h3>{gettext("Colour")}</h3>
      <form phx-change="agent_color" class="wx-agent-colors" id={"agent-colors-" <> @agent.id} role="radiogroup" aria-label={gettext("Colour")}>
        <input type="hidden" name="agent" value={@agent.id} />
        <label :for={c <- Wx.AgentColors.order()} class="wx-agent-swatch" title={Wx.AgentColors.name(c)} id={"agent-color-#{@agent.id}-#{c}"}>
          <input type="radio" name="agent_color" value={c} checked={Wx.AgentColors.of(@agent) == c} aria-label={Wx.AgentColors.name(c)} />
          <svg viewBox="0 0 20 20" width="28" height="28" aria-hidden="true"><path d={Wx.AgentColors.hexagon()} style={"fill:var(--agent-#{c})"} /><rect
            :for={e <- if(Wx.AgentColors.of(@agent) == c, do: Wx.AgentColors.still_eyes(nil), else: [])} class="wx-agent-eye" x={e.x} y={e.y} width={e.width} height={e.height} rx={e.rx} /></svg>
        </label>
      </form>
      <p :if={@errors[{@agent.id, :color}]} class="wx-error">{@errors[{@agent.id, :color}]}</p>

      <h3>{gettext("Folders")}</h3>
      <p :if={@folders == []} class="wx-quiet" id={"agent-nowhere-" <> @agent.id}>{gettext("No lists yet. Share a list with it, or add it to a shared folder.")}</p>
      <label :for={f <- @folders} class="wx-check" id={"agent-folder-#{@agent.id}-#{f.id}"}>
        <input type="checkbox" checked={in_folder?(@agent, @places, f.id)} phx-click="agent_folder" phx-value-agent={@agent.id} phx-value-folder={f.id}
          phx-value-on={to_string(!in_folder?(@agent, @places, f.id))} /> <bdi>{f.title}</bdi>
      </label>
      <% lists = lists_only(@agent, @places) %>
      <p :if={lists != []} class="wx-quiet" id={"agent-lists-" <> @agent.id}>{gettext("Also on %{lists}.", lists: Enum.map_join(lists, ", ", & &1.title))}</p>
      <p :if={@errors[{@agent.id, :folder}]} class="wx-error">{@errors[{@agent.id, :folder}]}</p>

      <h3>{gettext("Connected")}</h3>
      <p :if={@agent.sign_ins == [] and @connections == []} class="wx-quiet" id={"agent-no-sign-ins-" <> @agent.id}>{gettext("Nothing yet.")}</p>
      <div :for={d <- @agent.sign_ins} class="wx-row wx-agent-connected" id={"agent-sign-in-" <> d.id}>
        <span class="wx-grow"><bdi>{d.name}</bdi> <span class="wx-quiet">{used(d.last_used_at)}</span></span>
        <button phx-click="agent_sign_out" phx-value-id={@agent.id} phx-value-sign-in={d.id} class="wx-link-danger">{gettext("Revoke")}</button>
      </div>
      <div :for={c <- @connections} class="wx-row wx-agent-connected" id={"agent-connection-" <> c.id}>
        <span class="wx-grow"><bdi>{c.name}</bdi> <span class="wx-quiet">{used(c.last_used_at)}</span></span>
        <button phx-click="agent_disconnect" phx-value-id={@agent.id} phx-value-connection={c.id} class="wx-link-danger">{gettext("Disconnect")}</button>
      </div>
      <p :if={@errors[{@agent.id, :sign_in}]} class="wx-error">{@errors[{@agent.id, :sign_in}]}</p>

      <details open={@shown[:setup] == true or @shown[:token] != nil} id={"agent-setup-" <> @agent.id}>
        <summary onclick="event.preventDefault()" phx-click="toggle" phx-value-id={@agent.id} phx-value-what="setup">{gettext("Setup prompt")}</summary>
        <p class="wx-quiet">{gettext("Paste this into the agent (Claude Code, or any agent that can run commands). It sets itself up with wx, and asks you to allow it in your browser. A chat that can't run commands adds the MCP address instead.")}</p>
        <div class="wx-row">
          <textarea readonly rows="8" id={"agent-watch-prompt-" <> @agent.id} class="wx-grow" onclick="this.select()">{@agent.prompts.watch}</textarea>
          <button type="button" phx-click={JS.dispatch("wx:copy", to: "#agent-watch-prompt-" <> @agent.id)}>{gettext("Copy")}</button>
        </div>
        <div :if={@shown[:token]} class="wx-created-url" id={"agent-token-" <> @agent.id}>
          <div class="wx-row">
            <input readonly value={@shown.token} id={"agent-token-value-" <> @agent.id} class="wx-grow" onclick="this.select()" />
            <button type="button" phx-click={JS.dispatch("wx:copy", to: "#agent-token-value-" <> @agent.id)}>{gettext("Copy")}</button>
          </div>
          <p class="wx-hint">{gettext("Shown only now: it goes when you leave this page. Anyone with it can act as %{name} in its lists.", name: @agent.name)}</p>
        </div>
        <button :if={!@shown[:token]} phx-click="agent_token" phx-value-id={@agent.id} id={"agent-new-token-" <> @agent.id} class="wx-link">{gettext("It can't sign in? Make a token instead")}</button>
        <p :if={@errors[{@agent.id, :token}]} class="wx-error">{@errors[{@agent.id, :token}]}</p>
      </details>

      <button :if={@confirm != {:delete, @agent.id}} phx-click="delete_agent" phx-value-id={@agent.id} class="wx-link-danger" id={"agent-delete-" <> @agent.id}>{gettext("Delete Agent…")}</button>
      <div :if={@confirm == {:delete, @agent.id}} class="wx-row wx-confirm" id={"agent-confirm-delete-" <> @agent.id}>
        <span class="wx-grow">{gettext("Delete %{name}? It leaves every list it's on, and whatever is signed in as it stops working. Its comments stay.", name: @agent.name)}</span>
        <button phx-click="cancel">{gettext("Cancel")}</button>
        <button phx-click="delete_agent" phx-value-id={@agent.id} phx-value-confirmed="true" class="wx-danger">{gettext("Delete Agent")}</button>
      </div>
      <p :if={@errors[{@agent.id, :delete}]} class="wx-error">{@errors[{@agent.id, :delete}]}</p>
    </div>
    """
  end
end
