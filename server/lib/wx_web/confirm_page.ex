defmodule WxWeb.ConfirmPage do
  @moduledoc """
  A page with one button, for links in emails and invite links (`/account/emails/…`,
  `/join/…`, `/sign_in/…`): opening the link changes nothing (mail scanners open links
  to check them, and another site can send a browser to one); the button does it, with
  this page's forgery token.
  """
  use WxWeb, :html

  @doc "As a plug: never cached, never framed, no referrer (the address holds a secret)."
  def init(opts), do: opts

  def call(conn, _opts) do
    conn
    |> Plug.Conn.put_resp_header("cache-control", "no-store")
    |> Plug.Conn.put_resp_header("referrer-policy", "no-referrer")
    |> Plug.Conn.put_resp_header("content-security-policy", "frame-ancestors 'none'; base-uri 'none'")
  end

  @doc """
  The page: `id`, `title`, `text`, `action` (where the button posts), `button`, and `fields` (hidden).
  `app`: a link that does the same in the app, shown first; `refresh`: seconds until the page loads again.
  """
  def render(conn, opts) do
    assigns = %{
      id: opts[:id],
      title: opts[:title],
      text: opts[:text],
      action: opts[:action],
      button: opts[:button],
      fields: opts[:fields] || [],
      app: opts[:app],
      refresh: opts[:refresh],
      problem: nil,
      info: Phoenix.Flash.get(conn.assigns[:flash] || %{}, :info)
    }

    conn |> Plug.Conn.put_resp_content_type("text/html") |> Plug.Conn.send_resp(200, page(assigns) |> Phoenix.HTML.Safe.to_iodata())
  end

  @doc "The page saying why there's nothing to do."
  def problem(conn, message) do
    assigns = %{id: "confirm-problem", title: "Wxnderlist", text: nil, action: nil, button: nil, fields: [], app: nil, refresh: nil, problem: message, info: nil}
    conn |> Plug.Conn.put_resp_content_type("text/html") |> Plug.Conn.send_resp(200, page(assigns) |> Phoenix.HTML.Safe.to_iodata())
  end

  def page(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta :if={@refresh} http-equiv="refresh" content={@refresh} />
        <title>{gettext("Wxnderlist")}</title>
        <link phx-track-static rel="stylesheet" href={~p"/assets/css/app.css"} />
      </head>
      <body>
        <%!-- The sign-in page's colours (the Classic theme, light or dark as the system is). Built from the built-in themes only: safe unescaped. --%>
        <style><%= Phoenix.HTML.raw(Wx.Theme.stylesheet("html:has(#wx-signin), #wx-signin", Wx.Theme.default_name())) %></style>
        <style>
          #wx-signin .wx-signin-card { width: min(380px, 92vw); margin: 24px auto; line-height: 1.4; overflow-wrap: anywhere; }
          #wx-signin h1 { line-height: 1.15; }
        </style>
        <style :if={@app}>
          #wx-signin .wx-open-app { background: var(--solid-base); color: var(--on-solid); border-radius: 8px; padding: 12px; font-weight: 600; text-align: center; text-decoration: none; }
          #wx-signin .wx-open-app:hover { background: var(--solid-hover); }
          #wx-signin .wx-in-browser { background: transparent; color: var(--fg-primary); border: 1px solid var(--border-base); padding: 11px; }
          #wx-signin #get-app { color: color-mix(in srgb, var(--fg-primary) 72%, transparent); }
          #wx-signin .wx-hint a { text-decoration: underline; }
        </style>
        <main class="wx-signin wx-signin-themed" id="wx-signin">
          <form class="wx-signin-card" id={@id} action={@action} method="post">
            <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
            <input :for={{name, value} <- @fields} type="hidden" name={name} value={value} />
            <h1>{@title}</h1>
            <p :if={@info} class="wx-hint">{@info}</p>
            <p :if={@text}>{@text}</p>
            <p :if={@problem} role="alert" class="wx-error">{@problem}</p>
            <a :if={@app} id="open-app" href={@app} class="wx-open-app">{gettext("Open in the Wxnderlist App")}</a>
            <button :if={@button} type="submit" class={@app && "wx-in-browser"}>{@button}</button>
            <p :if={@app} id="get-app" class="wx-hint">{gettext("Nothing happens? Get or update the app for")} <a href="https://wxnderlist.app/beta">{gettext("iPhone and iPad")}</a> {gettext("or")} <a href="https://wxnderlist.app/mac">{gettext("Mac")}</a>{gettext(", then come back to this page.")}</p>
            <p :if={!@app}><a href="/app">{gettext("Open Wxnderlist")}</a></p>
          </form>
        </main>
      </body>
    </html>
    """
  end
end
