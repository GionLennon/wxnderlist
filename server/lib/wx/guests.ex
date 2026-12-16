defmodule Wx.Guests do
  @moduledoc """
  Trying Wx without an account (docs/guests.md). The server makes an ordinary
  account with a stand-in address; the device's token is the only way in. Adding
  an email or Apple ID turns it into a full account, with everything still in it.

  A guest works alone: no inviting, joining or invite links until then. At most a
  few new guests a day from one network (kept in memory, hashed, for a day), and
  some in all. Guests nobody has used for 90 days are deleted.

  On when `TRY_WITHOUT_ACCOUNT` is `on` (development and tests: always), and never on a
  self-hosted server (Wx.SelfHosted).
  """

  use GenServer
  import Ecto.Query
  alias Wx.{Accounts, ApiToken, Repo, SignIn, User}
  alias Wx.Sync.{Result, Tree}

  @domain "@guests.wxnderlist.invalid"
  @per_network 5
  @per_day 2_000
  @table :wx_new_guests
  @name "Me"

  def on?, do: Application.get_env(:wxnderlist, :try_without_account, false) and not Wx.SelfHosted.on?()

  def domain, do: @domain

  def guest?(%User{email: email}) when is_binary(email), do: String.ends_with?(email, @domain)
  def guest?(_), do: false

  @doc "`:ok`, or why a guest can't (things that need other people)."
  def full_account(%User{kind: "agent", owner_id: owner_id}) when is_binary(owner_id) do
    # An agent shares for its person: a guest's agent can't share either.
    case Wx.Repo.get(User, owner_id) do
      %User{kind: "person"} = owner -> full_account(owner)
      _ -> {:error, {:invalid, "Add your email in Settings first. Then you can share."}}
    end
  end

  def full_account(user) do
    if guest?(user), do: {:error, {:invalid, "Add your email in Settings first. Then you can share."}}, else: :ok
  end

  @doc "A new guest from `ip`: `{:ok, %{user, token}}`."
  def create(ip, opts \\ []) do
    cond do
      not on?() ->
        {:error, :off}

      not room?(ip) ->
        {:error, :rate_limited}

      true ->
        {:ok, user} = Accounts.create_user(%{"email" => "guest-#{Wx.UUIDv7.generate()}" <> @domain, "name" => @name})
        {:ok, _} = Wx.SampleList.create(user)
        Wx.Security.signed_in(user, opts[:device], "guest", true)
        {:ok, %{user: user, token: Accounts.issue_token(user, opts[:device])}}
    end
  end

  # ── Keeping it ───────────────────────────────────────────────────────────

  @doc "Step one of adding an email: sends it a code, like signing in."
  def start_email(%User{} = user, email) when is_binary(email) do
    with :ok <- may_keep(user), do: SignIn.start(email, code_needed: true)
  end

  def start_email(_user, _email), do: {:error, {:invalid, "Enter your email."}}

  @doc "Step two: the code. Whether the address has an account is only told to whoever reads its mail."
  def finish_email(%User{} = user, email, code) when is_binary(email) and is_binary(code) do
    email = SignIn.normalize(email)

    with :ok <- may_keep(user),
         :ok <- SignIn.confirm(email, code) do
      keep(user, email, %{})
    end
  end

  def finish_email(_user, _email, _code), do: {:error, {:invalid, "Enter your email and the code."}}

  @doc "Adds an Apple ID instead. `secret`: what the app sent with the token (Wx.AppleAuth)."
  def add_apple(%User{} = user, identity_token, name, secret \\ nil) do
    with :ok <- may_keep(user),
         {:ok, %{"sub" => sub} = claims} <- Wx.AppleAuth.verify_from_app(identity_token, secret),
         nil <- Repo.one(from u in User, where: u.apple_sub == ^sub and is_nil(u.deleted_at)),
         email when is_binary(email) <- Wx.AppleAuth.verified_email(claims) || {:error, {:invalid, "Apple didn't share an email. Add your email instead."}} do
      keep(user, email, %{apple_sub: sub}, name)
    else
      %User{} -> taken()
      {:error, {:invalid, _}} = error -> error
      other -> {:error, {:invalid, Wx.AppleAuth.unchecked_message(other)}}
    end
  end

  # A self-hosted server's accounts are made by an admin, also for a guest from before.
  defp may_keep(user) do
    cond do
      not guest?(user) -> {:error, {:invalid, "This account already has an email."}}
      Wx.SelfHosted.on?() -> {:error, {:invalid, Wx.SelfHosted.ask()}}
      true -> :ok
    end
  end

  defp taken, do: {:error, {:invalid, "That already has an account. Sign out here to use it; what's on this device stays in this one."}}

  defp keep(user, email, extra, name \\ nil) do
    Result.transact(fn ->
      [current] = Repo.all(from u in User, where: u.id == ^user.id and is_nil(u.deleted_at), lock: "FOR NO KEY UPDATE")
      name = if current.name == @name, do: blank(name) || email |> String.split("@") |> hd() |> String.capitalize(), else: current.name

      changeset = current |> User.changeset(%{"email" => email, "name" => name}) |> Ecto.Changeset.change(extra)

      # The address may be someone's extra one, which has an index of its own (Wx.UserEmails).
      case if(Wx.UserEmails.owner(email), do: {:error, :taken}, else: Repo.update(changeset)) do
        {:ok, _} ->
          users = Tree.bump(%{users: [user.id]})
          row = Repo.get!(User, user.id)
          %Result{value: row, changes: [row], users: users}

        {:error, _} ->
          {:error, :taken}
      end
    end)
    |> case do
      {:ok, result} ->
        Wx.Security.record(user, :account_kept)
        {:ok, result}

      {:error, :taken} ->
        taken()

      error ->
        error
    end
  end

  defp blank(nil), do: nil
  defp blank(s), do: if(String.trim(s) == "", do: nil, else: String.trim(s))

  # ── Not too many ─────────────────────────────────────────────────────────

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set])
    {:ok, :crypto.strong_rand_bytes(32), {:continue, :salt}}
  end

  # A new salt each start: what's kept can't be turned back into an address.
  @impl true
  def handle_continue(:salt, salt) do
    :ets.insert(@table, {:salt, salt})
    Process.send_after(self(), :day, 86_400_000)
    {:noreply, salt}
  end

  @impl true
  def handle_info(:day, salt) do
    clear()
    Process.send_after(self(), :day, 86_400_000)
    {:noreply, salt}
  end

  @doc false
  def clear, do: :ets.select_delete(@table, [{{{:"$1", :"$2"}, :_}, [], [true]}])

  defp room?(ip) do
    [{:salt, salt}] = :ets.lookup(@table, :salt)
    network = :crypto.hash(:sha256, [salt, :erlang.term_to_binary(Wx.Rates.network(ip))])
    mine = :ets.update_counter(@table, {:network, network}, 1, {{:network, network}, 0})
    all = if mine <= per_network(), do: :ets.update_counter(@table, {:all, :day}, 1, {{:all, :day}, 0}), else: 0
    mine <= per_network() and all <= @per_day
  end

  # Development raises it, for the app checks.
  defp per_network, do: Application.get_env(:wxnderlist, :guests_per_network, @per_network)

  # ── Abandoned ones ───────────────────────────────────────────────────────

  defmodule Sweeper do
    @moduledoc "Once a day: deletes guests no device has used for 90 days (their token has stopped working by then)."
    use Oban.Worker, queue: :default, max_attempts: 3

    @impl true
    def perform(_job) do
      for user <- Wx.Guests.abandoned(), do: :ok = Wx.Accounts.delete_account(user)
      :ok
    end
  end

  @doc false
  def abandoned(limit \\ 500) do
    cutoff = Wx.Security.cutoff()

    Repo.all(
      from u in User,
        as: :user,
        where: like(u.email, ^("%" <> @domain)) and is_nil(u.deleted_at) and u.created_at < ^cutoff,
        where: not exists(from t in ApiToken, where: t.user_id == parent_as(:user).id and coalesce(t.last_used_at, t.created_at) > ^cutoff),
        order_by: u.id,
        limit: ^limit
    )
  end
end
