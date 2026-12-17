defmodule WxWeb.OAuthHTML do
  use WxWeb, :html

  defp reconnect(assigns) do
    ~H"""
    <div :if={@previous[@actor]} class="mcp-reconnect">
      <label>
        {gettext("Existing connections")}
        <select name={"replace[#{@actor}]"}>
          <option value="">{gettext("Keep existing connections")}</option>
          <option
            :for={g <- @previous[@actor]}
            value={g.id}
            data-scopes={Enum.join(g.scopes, " ")}
            selected={@choices.replace[@actor] == g.id}
          >
            {gettext("Replace · %{date} · %{id}", date: WxWeb.DateText.strftime(g.created_at, "%b %d, %H:%M UTC"), id: String.slice(g.id, -6, 6))}
          </option>
        </select>
      </label>
      <p>{gettext("Replacing disconnects the selected connection once this sign-in succeeds.")}</p>
      <p :for={g <- @previous[@actor]} data-grant={g.id} hidden>
        {gettext("Last used %{date}", date: if(g.last_used_at, do: DateTime.to_date(g.last_used_at), else: gettext("never")))} · {gettext("Read")}{if "wx:write" in g.scopes,
          do: " · " <> gettext("Write")}{if "wx:share" in g.scopes, do: " · " <> gettext("Sharing")}
      </p>
    </div>
    """
  end

  # Who's signed in, where it goes back to, and a way to switch: the same on both screens.
  defp who(assigns) do
    ~H"""
    <p :if={@client_host}>{gettext("App information from")} <bdi>{@client_host}</bdi></p>
    <p :if={@local} class="wx-error">
      {gettext("This app runs on your computer. Only continue if you started this connection yourself.")}
    </p>
    <p :if={!@local}>
      {gettext("It takes you back to")} <strong><bdi>{@host}</bdi></strong>{gettext(". Only allow it if you know that site. The app supplies its own name.")}
    </p>
    <p>
      {gettext("You're %{name} (%{email}).", name: @current_user.name, email: @current_user.email)}
      <button class="switch" name="decision" value="switch">{gettext("Not you?")}</button>
    </p>
    <p :if={@problem} role="alert" class="wx-error">{@problem}</p>
    """
  end

  defp permissions(assigns) do
    ~H"""
    <fieldset>
      <legend>{gettext("It can")}</legend>
      <label><input type="checkbox" checked disabled />{gettext("Read lists and to-dos")}</label>
      <label>
        <input type="checkbox" name="wx:write" value="yes" checked={@choices.write} disabled={"wx:write" not in @req.scopes} />{gettext("Write, including deleting lists and to-dos")}
      </label>
      <label>
        <input type="checkbox" name="wx:share" value="yes" checked={@choices.share} disabled={"wx:share" not in @req.scopes} />{gettext("Sharing and managing members")}
      </label>
      <p :if={"wx:share" not in @req.scopes}>{gettext("The app hasn’t requested Sharing.")}</p>
      <p :if={"offline_access" in @req.scopes}>{gettext("The app can stay connected while you're away.")}</p>
    </fieldset>
    """
  end

  defp buttons(assigns) do
    ~H"""
    <div class="wx-row">
      <button type="submit" name="decision" value="allow" disabled={@disabled}>{gettext("Allow")}</button>
      <button type="submit" name="decision" value="cancel">{gettext("Cancel")}</button>
    </div>
    <p>{gettext("Change or disconnect it any time in Settings ▸ Agents.")}</p>
    """
  end

  def consent(assigns) do
    ~H"""
    <main class="wx-signin">
      <form class="wx-signin-card mcp-consent" action="/oauth/consent" method="post" id="connect">
        <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
        <input type="hidden" name="ticket" value={@ticket} />
        <h1>{gettext("Connect")} <bdi>{@req.client_name}</bdi> {gettext("to Wxnderlist")}</h1>
        <.who client_host={@client_host} local={@local} host={@host} current_user={@current_user} problem={@problem} />
        <fieldset>
          <legend>{gettext("It acts")}</legend>
          <label class="choice">
            <input type="radio" name="mode" value="self" checked={@choices.mode == "self"} />
            <span><strong>{gettext("As me")}</strong> <small>{gettext("It sees what you see. What it sends is from you, and says “via” its name.")}</small></span>
          </label>
          <label class="choice">
            <input type="radio" name="mode" value="agent" checked={@choices.mode == "agent"} />
            <span><strong>{gettext("As an agent")}</strong> <small>{gettext("A member with its own name. People can mention it and send it work.")}</small></span>
          </label>
        </fieldset>
        <label class="name-field" id="connect-name">
          <span>{gettext("Name")} <input type="text" name="name" value={@choices.name} maxlength="96" required /></span>
          <small class="if-self">{gettext("What it's called in your settings.")}</small>
          <small class="if-agent">{gettext("The new agent's name: people see it and mention it.")}</small>
        </label>
        <div class="if-self">
          <.reconnect previous={@previous} actor={@current_user.id} choices={@choices} />
        </div>
        <fieldset class="if-agent" id="connect-folders">
          <legend>{gettext("Works in")}</legend>
          <p :if={@folders != []}>{gettext("It joins these shared folders as an editor. Or share lists with it later.")}</p>
          <label :for={f <- @folders}>
            <input type="checkbox" name="folders[]" value={f.id} checked={f.id in @choices.folders} />{f.title}
          </label>
          <p :if={@folders == []}>{gettext("Share a list with it once it's made.")}</p>
        </fieldset>
        <.permissions req={@req} choices={@choices} />
        <.buttons disabled={false} />
      </form>
    </main>
    """
  end

  # Signing in again as an agent you already have: nothing new is made, so no name and no choice.
  def again(assigns) do
    ~H"""
    <main class="wx-signin">
      <form class="wx-signin-card mcp-consent" action="/oauth/consent" method="post" id="connect-again">
        <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
        <input type="hidden" name="ticket" value={@ticket} />
        <input type="hidden" name="mode" value="agent" />
        <input type="hidden" name="agent" value={@again.id} />
        <h1>{gettext("Sign in as")} <bdi>{@again.name}</bdi></h1>
        <p id="again-what">
          <bdi>{@req.client_name}</bdi> {gettext("signs in as your agent %{name}%{where}. Nothing new is made.", name: @again.name, where: where(@again))}
        </p>
        <.who client_host={@client_host} local={@local} host={@host} current_user={@current_user} problem={@problem} />
        <p :if={@again.folders == [] and @again.lists == []} id="again-nowhere">
          {gettext("%{name} isn't in a list yet: share one with it, and it can work there.", name: @again.name)}
        </p>
        <.reconnect previous={@previous} actor={@again.id} choices={@choices} />
        <.permissions req={@req} choices={@choices} />
        <.buttons disabled={false} />
      </form>
    </main>
    """
  end

  @doc "Where an agent works, for a sentence: \", in Team, Trip\" (nothing when nowhere)."
  def where(%{folders: [], lists: []}), do: ""

  def where(agent) do
    names = Enum.map(agent.folders, & &1.title) ++ Enum.map(agent.lists, & &1.title)
    shown = Enum.take(names, 3)
    more = length(names) - length(shown)
    gettext(", in %{names}", names: Enum.join(shown, ", ")) <> if(more > 0, do: " " <> gettext("and %{count} more", count: more), else: "")
  end
end
