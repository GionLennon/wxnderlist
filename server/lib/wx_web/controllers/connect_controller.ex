defmodule WxWeb.ConnectController do
  @moduledoc """
  Where a person allows `wx login --agent` (`Wx.AgentSignIn`): /connect asks for the code `wx`
  shows, /connect/CODE is that request. Signing in comes back here (`WxWeb.Auth.sign_in/3`).
  """
  use WxWeb, :controller
  alias Wx.AgentSignIn

  plug :put_view, html: WxWeb.ConnectHTML
  plug :put_layout, false
  plug :private
  plug :person
  plug :limit

  defp private(conn, _) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("referrer-policy", "no-referrer")
    |> put_resp_header("content-security-policy", "frame-ancestors 'none'; base-uri 'none'")
  end

  defp person(conn, _) do
    case conn.assigns.current_user do
      %Wx.User{kind: "person"} -> delete_session(conn, :connect_to)
      _ -> sign_in(conn)
    end
  end

  # The path is this controller's own, never one from the request.
  defp sign_in(conn) do
    code = AgentSignIn.normalize(conn.params["code"])
    to = if code, do: "/connect/" <> AgentSignIn.shown(code), else: "/connect"
    conn |> delete_session(:mcp_request) |> put_session(:connect_to, to) |> redirect(to: "/sign_in") |> halt()
  end

  # Codes can't be guessed by trying them.
  defp limit(conn, _) do
    case Wx.Rates.check(:agent_sign_in_code, person: conn.assigns.current_user.id) do
      :ok -> conn
      {:error, {:rate_limited, action, wait}} -> conn |> put_status(429) |> render(:enter, problem: Wx.Rates.message(action, wait)) |> halt()
    end
  end

  def enter(conn, %{"code" => typed}) do
    case AgentSignIn.normalize(typed) do
      nil -> render(conn, :enter, problem: "That isn't a code. It's eight letters, like BCDF-GHJK.")
      code -> redirect(conn, to: "/connect/" <> AgentSignIn.shown(code))
    end
  end

  def enter(conn, _), do: render(conn, :enter, problem: nil)

  def show(conn, %{"code" => code}), do: present(conn, AgentSignIn.waiting(code), nil, %{})

  def answer(conn, %{"code" => code} = params) do
    case params["decision"] do
      "switch" ->
        Wx.Accounts.revoke_token(get_session(conn, :token))
        conn |> clear_session() |> configure_session(renew: true) |> sign_in()

      "allow" ->
        choice = if params["agent"] == "new", do: {:new, params["name"]}, else: params["agent"]

        case AgentSignIn.allow(conn.assigns.current_user, code, choice) do
          {:ok, agent} -> render(conn, :done, agent: agent)
          {:error, {:invalid, message}} -> present(conn, AgentSignIn.waiting(code), message, params)
          {:error, :gone} -> present(conn, nil, nil, %{})
        end

      _ ->
        AgentSignIn.deny(code)
        render(conn, :done, agent: nil)
    end
  end

  defp present(conn, nil, _, _), do: render(conn, :enter, problem: "That code isn't waiting any more. Codes last 15 minutes and work once: run wx login again for a new one.")

  defp present(conn, request, problem, params) do
    user = conn.assigns.current_user
    agents = Wx.MCP.OAuth.agents_with_access(user)
    asked = AgentSignIn.asked_for(request, agents)
    # It asked by id for an agent that isn't this person's: they're signed in as someone else, or it was deleted.
    stranger = asked == nil and request.agent != nil and Wx.UUIDv7.valid?(request.agent)
    code = AgentSignIn.shown(request.code)
    conn = assign(conn, :elsewhere, AgentSignIn.elsewhere?(request, WxWeb.ClientIP.from_conn(conn)))

    if asked do
      # Signing in again as an agent you have: its own screen, so it's clear nothing new is made.
      render(conn, :again, request: request, code: code, agent: asked, problem: problem)
    else
      render(conn, :show,
        request: request,
        code: code,
        name: params["name"] || if(stranger, do: "", else: request.agent || "Claude"),
        problem: problem || if(stranger, do: "The agent it asked for isn't one of yours. Are you signed in as the right person? Otherwise it makes a new one.")
      )
    end
  end
end

defmodule WxWeb.ConnectHTML do
  use WxWeb, :html

  def enter(assigns) do
    ~H"""
    <main class="wx-signin">
      <form class="wx-signin-card mcp-consent" action="/connect" method="get">
        <h1>Sign in wx</h1>
        <p :if={@problem} role="alert" class="wx-error">{@problem}</p>
        <label>Code <input type="text" name="code" id="connect-code" autocomplete="off" autocapitalize="characters" spellcheck="false" placeholder="BCDF-GHJK" maxlength="20" autofocus /></label>
        <p>Enter the code wx login shows in your terminal.</p>
        <button type="submit">Continue</button>
      </form>
    </main>
    """
  end

  defp ago(at) do
    case DateTime.diff(DateTime.utc_now(), at, :minute) do
      n when n < 1 -> "just now"
      1 -> "a minute ago"
      n -> "#{n} minutes ago"
    end
  end

  defp shown_code(assigns) do
    ~H"""
    <p>wx on <strong><bdi>{@request.device}</bdi></strong> shows this code:</p>
    <p class="connect-code" id="connect-shown-code">{@code}</p>
    <p>It asked {ago(@request.created_at)}. Only allow it if you, or a coding agent working for you, just ran wx login and the code is the same.</p>
    <p :if={@elsewhere} role="alert" class="wx-error" id="connect-elsewhere">
      It asked from another network, not the one this browser is on. If someone sent you this link or code, don't allow it: they'd get into that agent's lists. It's fine if wx runs on a server of yours.
    </p>
    <p>
      You're {@current_user.name} ({@current_user.email}).
      <button class="switch" name="decision" value="switch">Not you?</button>
    </p>
    <p :if={@problem} role="alert" class="wx-error">{@problem}</p>
    """
  end

  # A new agent: "As an agent" always makes one, named here.
  def show(assigns) do
    ~H"""
    <main class="wx-signin">
      <form class="wx-signin-card mcp-consent" action={"/connect/" <> @code} method="post" id="connect-new">
        <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
        <input type="hidden" name="agent" value="new" />
        <h1>Let wx sign in as a new agent?</h1>
        <.shown_code request={@request} code={@code} current_user={@current_user} problem={@problem} elsewhere={@elsewhere} />
        <label class="name-field" id="connect-name">
          <span>Name <input type="text" name="name" value={@name} maxlength="96" required /></span>
          <small>The new agent's name: people see it and mention it.</small>
        </label>
        <p>A member with its own name: share lists with it, assign it to-dos or mention it. It can read and change the lists it's in, and nothing else of yours. Sign it out any time in Settings ▸ Agents.</p>
        <div class="wx-row">
          <button type="submit" name="decision" value="allow">Allow</button>
          <button type="submit" name="decision" value="cancel" formnovalidate>Cancel</button>
        </div>
      </form>
    </main>
    """
  end

  # Signing in again as an agent you already have.
  def again(assigns) do
    ~H"""
    <main class="wx-signin">
      <form class="wx-signin-card mcp-consent" action={"/connect/" <> @code} method="post" id="connect-again">
        <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
        <input type="hidden" name="agent" value={@agent.id} />
        <h1>Sign in as <bdi>{@agent.name}</bdi></h1>
        <p id="again-what">wx signs in as your agent {@agent.name}{WxWeb.OAuthHTML.where(@agent)}. Nothing new is made.</p>
        <.shown_code request={@request} code={@code} current_user={@current_user} problem={@problem} elsewhere={@elsewhere} />
        <p :if={@agent.folders == [] and @agent.lists == []} id="again-nowhere">{@agent.name} isn't in a list yet: share one with it, and it can work there.</p>
        <p>It can read and change the lists {@agent.name} is in, and nothing else of yours. Sign it out any time in Settings ▸ Agents.</p>
        <div class="wx-row">
          <button type="submit" name="decision" value="allow">Allow</button>
          <button type="submit" name="decision" value="cancel">Cancel</button>
        </div>
      </form>
    </main>
    """
  end

  def done(assigns) do
    ~H"""
    <main class="wx-signin">
      <div class="wx-signin-card mcp-consent">
        <h1 :if={@agent}>wx is signed in as <bdi>{@agent.name}</bdi></h1>
        <h1 :if={!@agent}>Not allowed</h1>
        <p :if={@agent}>You can close this page and go back to your terminal. If {@agent.name} isn't in a list yet, share one with it.</p>
        <p :if={!@agent}>wx wasn't signed in. You can close this page.</p>
        <p><a href="/app">Open Wxnderlist</a></p>
      </div>
    </main>
    """
  end
end
