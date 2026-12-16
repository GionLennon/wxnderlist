defmodule WxWeb.OAuthHTML do
  use WxWeb, :html

  defp reconnect(assigns) do
    ~H"""
    <div :if={@previous[@actor]} class="mcp-reconnect">
      <label>
        Existing connections
        <select name={"replace[#{@actor}]"}>
          <option value="">Keep existing connections</option>
          <option
            :for={g <- @previous[@actor]}
            value={g.id}
            data-scopes={Enum.join(g.scopes, " ")}
            selected={@choices.replace[@actor] == g.id}
          >
            Replace · {Calendar.strftime(g.created_at, "%b %d, %H:%M UTC")} · {String.slice(
              g.id,
              -6,
              6
            )}
          </option>
        </select>
      </label>
      <p>Replacing disconnects the selected connection once this sign-in succeeds.</p>
      <p :for={g <- @previous[@actor]} data-grant={g.id} hidden>
        Last used {if g.last_used_at, do: DateTime.to_date(g.last_used_at), else: "never"} · Read{if "wx:write" in g.scopes,
          do: " · Write"}{if "wx:share" in g.scopes, do: " · Sharing"}
      </p>
    </div>
    """
  end

  # Who's signed in, where it goes back to, and a way to switch: the same on both screens.
  defp who(assigns) do
    ~H"""
    <p :if={@client_host}>App information from <bdi>{@client_host}</bdi></p>
    <p :if={@local} class="wx-error">
      This app runs on your computer. Only continue if you started this connection yourself.
    </p>
    <p :if={!@local}>
      It takes you back to <strong><bdi>{@host}</bdi></strong>. Only allow it if you know that site. The app supplies its own name.
    </p>
    <p>
      You're {@current_user.name} ({@current_user.email}).
      <button class="switch" name="decision" value="switch">Not you?</button>
    </p>
    <p :if={@problem} role="alert" class="wx-error">{@problem}</p>
    """
  end

  defp permissions(assigns) do
    ~H"""
    <fieldset>
      <legend>It can</legend>
      <label><input type="checkbox" checked disabled />Read lists and to-dos</label>
      <label>
        <input type="checkbox" name="wx:write" value="yes" checked={@choices.write} disabled={"wx:write" not in @req.scopes} />Write, including deleting lists and to-dos
      </label>
      <label>
        <input type="checkbox" name="wx:share" value="yes" checked={@choices.share} disabled={"wx:share" not in @req.scopes} />Sharing and managing members
      </label>
      <p :if={"wx:share" not in @req.scopes}>The app hasn’t requested Sharing.</p>
      <p :if={"offline_access" in @req.scopes}>The app can stay connected while you're away.</p>
    </fieldset>
    """
  end

  defp buttons(assigns) do
    ~H"""
    <div class="wx-row">
      <button type="submit" name="decision" value="allow" disabled={@disabled}>Allow</button>
      <button type="submit" name="decision" value="cancel">Cancel</button>
    </div>
    <p>Change or disconnect it any time in Settings ▸ Agents.</p>
    """
  end

  def consent(assigns) do
    ~H"""
    <main class="wx-signin">
      <form class="wx-signin-card mcp-consent" action="/oauth/consent" method="post" id="connect">
        <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
        <input type="hidden" name="ticket" value={@ticket} />
        <h1>Connect <bdi>{@req.client_name}</bdi> to Wxnderlist</h1>
        <.who client_host={@client_host} local={@local} host={@host} current_user={@current_user} problem={@problem} />
        <fieldset>
          <legend>It acts</legend>
          <label class="choice">
            <input type="radio" name="mode" value="self" checked={@choices.mode == "self"} />
            <span><strong>As me</strong> <small>It sees what you see. What it sends is from you, and says “via” its name.</small></span>
          </label>
          <label class="choice">
            <input type="radio" name="mode" value="agent" checked={@choices.mode == "agent"} />
            <span><strong>As an agent</strong> <small>A member with its own name. People can mention it and send it work.</small></span>
          </label>
        </fieldset>
        <label class="name-field" id="connect-name">
          <span>Name <input type="text" name="name" value={@choices.name} maxlength="96" required /></span>
          <small class="if-self">What it's called in your settings.</small>
          <small class="if-agent">The new agent's name: people see it and mention it.</small>
        </label>
        <div class="if-self">
          <.reconnect previous={@previous} actor={@current_user.id} choices={@choices} />
        </div>
        <fieldset class="if-agent" id="connect-folders">
          <legend>Works in</legend>
          <p :if={@folders != []}>It joins these shared folders as an editor. Or share lists with it later.</p>
          <label :for={f <- @folders}>
            <input type="checkbox" name="folders[]" value={f.id} checked={f.id in @choices.folders} />{f.title}
          </label>
          <p :if={@folders == []}>Share a list with it once it's made.</p>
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
        <h1>Sign in as <bdi>{@again.name}</bdi></h1>
        <p id="again-what">
          <bdi>{@req.client_name}</bdi> signs in as your agent {@again.name}{where(@again)}. Nothing new is made.
        </p>
        <.who client_host={@client_host} local={@local} host={@host} current_user={@current_user} problem={@problem} />
        <p :if={@again.folders == [] and @again.lists == []} id="again-nowhere">
          {@again.name} isn't in a list yet: share one with it, and it can work there.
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
    ", in " <> Enum.join(shown, ", ") <> if(more > 0, do: " and #{more} more", else: "")
  end
end
