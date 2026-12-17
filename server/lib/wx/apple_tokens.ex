defmodule Wx.AppleTokens do
  @moduledoc """
  Apple's rule for apps with Sign in with Apple (App Review guideline 5.1.1(v)): deleting an
  account revokes the person's Apple tokens.

  A sign-in with Apple that comes with an authorization code (the apps send it, the web sign-in
  gets it) trades the code for a refresh token in the background (`keep/4`, the `Exchange` job),
  and keeps it encrypted on the account with the client it was given to (the app's bundle id, or
  the web's Services ID). Deleting the account revokes it (`revoke/1`, the `Revoke` job). Accounts
  that signed in before this have no token, and nothing is revoked for them.

  Off unless configured, as on a self-hosted server (config/runtime.exs reads
  `APPLE_SIGN_IN_KEY` or `APPLE_SIGN_IN_KEY_PATH`, `APPLE_SIGN_IN_KEY_ID`, `APPLE_TEAM_ID`): a key
  with Sign in with Apple turned on, from Apple's developer site.

      config :wxnderlist, :apple_sign_in, key: "-----BEGIN PRIVATE KEY-----…", key_id: "ABC123", team_id: "TEAM123", req_options: []
  """
  require Logger
  import Ecto.Query
  alias Wx.{Repo, Secrets, User}
  alias Wx.Push.JWT

  @apple "https://appleid.apple.com"

  def configured?, do: Wx.AppleAuth.on?() and config()[:key] not in [nil, ""]

  defp config, do: Application.get_env(:wxnderlist, :apple_sign_in, [])

  @doc "What Apple takes as our client secret: an ES256 JWT from our key, for `client_id`, good for five minutes."
  def client_secret(client_id, now \\ System.system_time(:second)) do
    c = config()
    JWT.sign(%{alg: "ES256", kid: c[:key_id]}, %{iss: c[:team_id], iat: now, exp: now + 300, aud: @apple, sub: client_id}, JWT.private_key_from_pem(c[:key]))
  end

  @doc """
  After `user` signed in with Apple and the app (or the web) sent Apple's authorization code: trades
  it for a refresh token in the background. `client_id` is who the code was given to (the identity
  token's audience); a web sign-in's code needs its `redirect_uri` too. Nothing without a code, or when off.
  """
  def keep(user, code, client_id, redirect_uri \\ nil)

  def keep(%User{} = user, code, client_id, redirect_uri) when is_binary(code) and code != "" and is_binary(client_id) do
    if configured?() do
      %{user_id: user.id, code: Secrets.encrypt(code, "apple code"), client_id: client_id, redirect_uri: redirect_uri}
      |> __MODULE__.Exchange.new()
      |> Oban.insert()
    end

    :ok
  end

  def keep(_user, _code, _client_id, _redirect_uri), do: :ok

  @doc "When `user` is deleted: their refresh token goes from the account at once, and is revoked at Apple in the background."
  def revoke(%User{apple_refresh_token: token, apple_client_id: client_id} = user) when is_binary(token) and is_binary(client_id) do
    Repo.update_all(where(User, id: ^user.id), set: [apple_refresh_token: nil, apple_client_id: nil])
    %{token: token, client_id: client_id} |> __MODULE__.Revoke.new() |> Oban.insert()
    :ok
  end

  def revoke(_user), do: :ok

  @doc false
  def post(path, form) do
    Req.post(@apple <> path, [form: form, retry: false, receive_timeout: 10_000] ++ (config()[:req_options] || []))
  end

  defmodule Exchange do
    @moduledoc "Trades an authorization code for a refresh token (Wx.AppleTokens.keep/4). A code works once, for five minutes."
    use Oban.Worker, queue: :default, max_attempts: 3

    @impl true
    def perform(%Oban.Job{args: %{"user_id" => user_id, "code" => sealed, "client_id" => client_id} = args}) do
      with true <- Wx.AppleTokens.configured?() || {:cancel, :off},
           {:ok, code} <- Wx.Secrets.decrypt(sealed, "apple code"),
           form = [client_id: client_id, client_secret: Wx.AppleTokens.client_secret(client_id), code: code, grant_type: "authorization_code"],
           form = if(args["redirect_uri"], do: form ++ [redirect_uri: args["redirect_uri"]], else: form),
           {:ok, %{status: 200, body: %{"refresh_token" => refresh}}} <- Wx.AppleTokens.post("/auth/token", form) do
        sealed = Wx.Secrets.encrypt(refresh, "apple refresh token")

        case Wx.Repo.get(Wx.User, user_id) do
          # Deleted meanwhile: revoke it at once.
          %Wx.User{deleted_at: nil} = user ->
            Wx.Repo.update_all(Ecto.Query.where(Wx.User, id: ^user.id), set: [apple_refresh_token: sealed, apple_client_id: client_id])
            :ok

          _gone ->
            Wx.AppleTokens.Revoke.new(%{token: sealed, client_id: client_id}) |> Oban.insert()
            :ok
        end
      else
        {:cancel, _} = cancel -> cancel
        {:error, :unreadable} -> {:cancel, :unreadable}
        # A used or expired code, or one for another client: trying again won't help.
        {:ok, %{status: 400, body: body}} -> {:cancel, {:apple, body["error"]}}
        other -> {:error, other}
      end
    end
  end

  defmodule Revoke do
    @moduledoc "Revokes a refresh token at Apple (Wx.AppleTokens.revoke/1)."
    use Oban.Worker, queue: :default, max_attempts: 10
    require Logger

    @impl true
    def perform(%Oban.Job{args: %{"token" => sealed, "client_id" => client_id}}) do
      with true <- Wx.AppleTokens.configured?() || {:cancel, :off},
           {:ok, token} <- Wx.Secrets.decrypt(sealed, "apple refresh token"),
           form = [client_id: client_id, client_secret: Wx.AppleTokens.client_secret(client_id), token: token, token_type_hint: "refresh_token"],
           {:ok, %{status: 200}} <- Wx.AppleTokens.post("/auth/revoke", form) do
        :ok
      else
        {:cancel, _} = cancel -> cancel
        {:error, :unreadable} -> {:cancel, :unreadable}
        {:ok, %{status: 400, body: body}} -> {:cancel, {:apple, body["error"]}}
        other -> {:error, other}
      end
    end
  end
end
