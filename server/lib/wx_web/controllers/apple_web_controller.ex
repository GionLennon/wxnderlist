defmodule WxWeb.AppleWebController do
  @moduledoc """
  Apple's web sign-in, for the web app and the Mac download (which can't use
  the built-in kind: Apple allows that only in App Store apps).

  1. `start`: we send the browser to Apple, with a signed `state` and a `nonce`.
     - The Mac app opens `/auth/apple?challenge=…` in a sign-in sheet. The
       challenge is the SHA-256 of a secret only the app knows (the verifier).
     - The web app opens `/auth/apple`; the verifier goes in its session.
  2. `callback`: Apple posts the result here from its own page. We check
     Apple's token (and that its nonce is ours), sign in like any Apple
     sign-in, and seal the reply in a code that lasts 5 minutes.
     - The Mac app gets `wxnderlist://apple-sign-in?code=…`, which the sheet catches.
     - The web app goes on to `finish`.
  3. The code is only good with the verifier: the Mac app sends both to
     `POST /api/sign_in/apple/web`; `finish` takes the verifier from the session.

  Off unless `APPLE_SERVICES_ID` is set. Apple only allows return addresses
  registered in the developer site (https, never localhost).
  """
  use WxWeb, :controller

  alias Wx.AppleAuth

  @state_salt "apple web state"
  @code_salt "apple web code"

  def start(conn, params) do
    challenge = params["challenge"]

    cond do
      not AppleAuth.web_on?() ->
        conn |> put_status(404) |> text(gettext("This server doesn't offer Sign in with Apple."))

      is_binary(challenge) ->
        if byte_size(challenge) in 43..128,
          do: to_apple(conn, %{"c" => challenge, "d" => device(params["device"])}),
          else: conn |> put_status(422) |> text("Bad challenge.")

      # Apple returns to the server's own name, and the session cookie has to be there too: a
      # browser on another name (the host's own address for the server) goes there first.
      # `moved` so that a proxy that changes the name can't send it round forever.
      elsewhere?(conn) and params["moved"] == nil ->
        redirect(conn, external: WxWeb.Endpoint.url() <> "/auth/apple?moved=1")

      true ->
        verifier = random()
        conn |> put_session(:apple_verifier, verifier) |> to_apple(%{"c" => hash(verifier), "d" => WxWeb.Browser.name(conn), "w" => true})
    end
  end

  def callback(conn, params) do
    state =
      case Phoenix.Token.verify(WxWeb.Endpoint, @state_salt, params["state"] || "", max_age: 900) do
        {:ok, state} -> state
        _ -> nil
      end

    result =
      cond do
        is_nil(state) ->
          {:error, "expired"}

        params["error"] == "user_cancelled_authorize" ->
          {:error, "cancelled"}

        true ->
          case AppleAuth.sign_in(params["id_token"], name: name(params["user"]), device: state["d"], nonce: state["n"],
                                 code: params["code"], redirect_uri: base_url(conn) <> "/auth/apple/callback") do
            {:ok, %{user: user, token: token, new_user: new?, new_account: guessed?}} ->
              reply = %{"token" => token, "user_id" => user.id, "email" => user.email, "new_user" => new?, "new_account" => guessed?, "name" => user.name}
              {:ok, Phoenix.Token.encrypt(WxWeb.Endpoint, @code_salt, %{"c" => state["c"], "reply" => reply})}

            {:error, :no_email} ->
              {:error, "no_email"}

            {:error, _} ->
              {:error, "invalid"}
          end
      end

    query =
      case result do
        {:ok, code} -> %{"code" => code}
        {:error, error} -> %{"error" => error}
      end

    if state && state["w"],
      do: redirect(conn, to: "/auth/apple/finish?" <> URI.encode_query(query)),
      else: redirect(conn, external: "wxnderlist://apple-sign-in?" <> URI.encode_query(query))
  end

  @doc "The web app's last step."
  def finish(conn, params) do
    verifier = get_session(conn, :apple_verifier)
    conn = delete_session(conn, :apple_verifier)

    with code when is_binary(code) <- params["code"],
         true <- is_binary(verifier),
         {:ok, %{"token" => token} = reply} <- redeem(code, verifier) do
      WxWeb.Auth.sign_in(conn, token, nil, new_account: reply["new_account"] == true, new_user: reply["new_user"] == true)
    else
      _ -> WxWeb.SessionController.render_form(conn, %{step: :email, error: message(params["error"])})
    end
  end

  @doc "The code and its verifier → the sign-in reply (token, user_id, email, new_user, new_account, name)."
  def redeem(code, verifier) do
    case Phoenix.Token.decrypt(WxWeb.Endpoint, @code_salt, code, max_age: 300) do
      {:ok, %{"c" => challenge, "reply" => reply}} ->
        if Plug.Crypto.secure_compare(hash(verifier), challenge), do: {:ok, reply}, else: :error

      _ ->
        :error
    end
  end

  @doc "Shown when Apple's sign-in doesn't finish."
  def message("cancelled"), do: nil
  def message("no_email"), do: gettext("Apple didn't share an email for this account. Sign in with your email once to link it.")
  def message(_), do: gettext("Sign in with Apple didn't work. Try again.")

  # Back to the name the sign-in began on (its session cookie is there), if it's one of this
  # server's (`:hosts`); otherwise the endpoint's own.
  defp base_url(conn) do
    if conn.host in Application.get_env(:wxnderlist, :hosts, []) do
      %URI{} = url = WxWeb.Endpoint.struct_url()
      URI.to_string(%{url | host: conn.host})
    else
      WxWeb.Endpoint.url()
    end
  end

  defp elsewhere?(conn) do
    hosts = Application.get_env(:wxnderlist, :hosts, [])
    hosts != [] and conn.host not in hosts
  end

  defp to_apple(conn, state) do
    nonce = random()
    signed = Phoenix.Token.sign(WxWeb.Endpoint, @state_salt, Map.put(state, "n", nonce))

    query =
      URI.encode_query(%{
        "client_id" => AppleAuth.services_id(),
        "redirect_uri" => base_url(conn) <> "/auth/apple/callback",
        "response_type" => "code id_token",
        "response_mode" => "form_post",
        "scope" => "name email",
        "state" => signed,
        "nonce" => nonce
      })

    redirect(conn, external: "https://appleid.apple.com/auth/authorize?" <> query)
  end

  # Apple sends the name only the first time: {"name": {"firstName": …, "lastName": …}, …}.
  defp name(json) when is_binary(json) do
    with {:ok, %{"name" => %{} = name}} <- Jason.decode(json) do
      [name["firstName"], name["lastName"]] |> Enum.filter(&(is_binary(&1) and &1 != "")) |> Enum.join(" ")
    else
      _ -> nil
    end
  end

  defp name(_), do: nil

  defp device(d) when is_binary(d) and d != "", do: String.slice(d, 0, 100)
  defp device(_), do: "Mac"

  defp random, do: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
  defp hash(verifier), do: Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false)
end
