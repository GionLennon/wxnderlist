defmodule Wx.AgentSignIn do
  @moduledoc """
  Signing `wx` in as an agent, allowed by its owner in a browser (docs/your-claude.md):

  1. `wx login --agent` makes its own token and sends it here (`start/1`). Only its hash is
     kept, and it signs nobody in yet. The reply is a short code; the page is /connect/CODE on the server `wx` was given.
  2. The owner opens the page on any device, checks the code, and allows it for one of their
     agents (`allow/3`). Now that token is the agent's.
  3. `wx` waits for the answer (`wait/2`): pushed, not polled. Asking again is harmless, since the
     answer holds nothing secret.

  It's only ever an agent, never the person: whoever is fooled into allowing a request
  that isn't theirs gives away that agent's lists, not their account.
  """

  import Ecto.Query
  alias Wx.{Accounts, Agents, ApiToken, Repo, User}

  @minutes 15
  # No vowels (no words), nothing that looks like something else.
  @letters ~c"BCDFGHJKLMNPQRSTVWXZ"

  defmodule Request do
    @moduledoc false
    use Ecto.Schema
    @primary_key {:id, :binary_id, autogenerate: false}
    schema "agent_sign_ins" do
      field :token_hash, :binary
      field :code, :string
      field :agent, :string
      field :device, :string
      field :allowed_id, :binary_id
      field :denied, :boolean, default: false
      field :expires_at, :utc_datetime_usec
      # A keyed hash of the network it came from (`network/1`), never the address.
      field :network, :binary
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end
  end

  @doc "`token`: 32 random bytes or more, made by `wx`. `agent`: the id or name it asks for. `device`: the computer's name. `ip`: where the request came from."
  def start(params, ip \\ nil)

  def start(%{"token" => token} = params, ip) when is_binary(token) and byte_size(token) in 43..200 do
    row =
      Repo.insert!(
        %Request{
          id: Wx.UUIDv7.generate(),
          token_hash: Accounts.hash_token(token),
          code: for(<<n <- :crypto.strong_rand_bytes(8)>>, into: "", do: <<Enum.at(@letters, rem(n, 20))>>),
          agent: text(params["agent"], 96),
          device: text(params["device"], 60) || "a computer",
          expires_at: DateTime.add(DateTime.utc_now(), @minutes * 60),
          network: network(ip)
        },
        on_conflict: :nothing
      )

    # Nothing inserted (this token or code is already waiting) reads as nothing here.
    if Repo.exists?(where(Request, id: ^row.id)),
      do: {:ok, %{code: shown(row.code), expires_in: @minutes * 60}},
      else: {:error, :invalid}
  end

  def start(_, _), do: {:error, :invalid}

  # An IPv6 network is the address's first half: each computer (and each hour) has its own second half.
  defp network({a, b, c, d, _, _, _, _}), do: network_hash({a, b, c, d})
  defp network({_, _, _, _} = ip), do: network_hash(ip)
  defp network(_), do: nil
  defp network_hash(parts), do: parts |> :erlang.term_to_binary() |> Wx.Secrets.derive("agent sign-in network") |> Wx.Secrets.hash()

  @doc """
  Whether a request came from another network than `ip` (the browser allowing it), as one
  someone else made and sent you would. False when either isn't known. It may also be fine:
  `wx` on a server, or one device on IPv4 and the other on IPv6.
  """
  def elsewhere?(%Request{network: from}, ip) do
    here = network(ip)
    from != nil and here != nil and from != here
  end

  defp text(value, most) when is_binary(value) do
    case value |> String.replace(~r/[[:cntrl:]]/u, "") |> String.trim() |> String.slice(0, most) do
      "" -> nil
      text -> text
    end
  end

  defp text(_, _), do: nil

  def shown(<<a::binary-size(4), b::binary-size(4)>>), do: a <> "-" <> b

  @doc "A code as typed (any case, with or without the dash), as it's kept; nil when it can't be one."
  def normalize(code) when is_binary(code) do
    code = code |> String.upcase() |> String.replace(~r/[\s-]/, "")
    if code =~ ~r/\A[#{@letters}]{8}\z/, do: code
  end

  def normalize(_), do: nil

  @doc "The request waiting under a code, or nil (unknown, answered or too old)."
  def waiting(code) do
    case normalize(code) do
      nil -> nil
      code -> Repo.one(waiting_query(code))
    end
  end

  defp waiting_query(code) do
    from r in Request, where: r.code == ^code and is_nil(r.allowed_id) and not r.denied and r.expires_at > ^DateTime.utc_now()
  end

  @doc "The agent a request asks for among `agents`, by id or else by name; nil when it's none of them."
  def asked_for(%Request{agent: nil}, _), do: nil

  def asked_for(%Request{agent: wanted}, agents) do
    Enum.find(agents, &(&1.id == wanted)) || Enum.find(agents, &(String.downcase(&1.name) == String.downcase(wanted)))
  end

  @doc "`choice`: one of your agents' ids, or `{:new, name}`. Makes the waiting token that agent's."
  def allow(%User{kind: "person"} = owner, code, choice) do
    Repo.transaction(fn ->
      request = Repo.one(from r in waiting_query(normalize(code) || ""), lock: "FOR UPDATE") || Repo.rollback(:gone)

      agent =
        case choose(owner, choice) do
          {:ok, agent} -> agent
          {:error, {:invalid, message}} -> Repo.rollback({:invalid, message})
          _ -> Repo.rollback({:invalid, "Choose one of your agents, or make a new one."})
        end

      Repo.insert!(%ApiToken{id: Wx.UUIDv7.generate(), user_id: agent.id, token_hash: request.token_hash, name: "wx on " <> request.device, last_used_at: DateTime.utc_now()})
      Repo.update_all(where(Request, id: ^request.id), set: [allowed_id: agent.id])
      {request, agent}
    end)
    |> case do
      {:ok, {request, agent}} ->
        Wx.Security.record(owner, :agent_signed_in, name: agent.name, device: "wx on " <> request.device)
        answered(request)
        {:ok, agent}

      error ->
        error
    end
  end

  def allow(_, _, _), do: {:error, :gone}

  defp choose(owner, {:new, name}) do
    if is_binary(name) and String.length(name) <= 96, do: Agents.create_identity(owner, name, nil), else: {:error, {:invalid, "Give the agent a name of up to 96 characters."}}
  end

  defp choose(owner, id), do: Agents.owned(owner, id)

  def deny(code) do
    with %Request{} = request <- waiting(code) do
      Repo.update_all(from(r in Request, where: r.id == ^request.id and is_nil(r.allowed_id)), set: [denied: true])
      answered(request)
    end

    :ok
  end

  defp topic(hash), do: "agent_sign_in:" <> Base.url_encode64(hash)
  defp answered(request), do: Phoenix.PubSub.broadcast(Wx.PubSub, topic(request.token_hash), :agent_sign_in)

  @doc "What became of `wx`'s request: `:allowed`, `:denied`, `:expired`, or `:waiting` if nobody answered within `ms`."
  def wait(token, ms \\ 25_000)

  def wait(token, ms) when is_binary(token) do
    hash = Accounts.hash_token(token)
    Phoenix.PubSub.subscribe(Wx.PubSub, topic(hash))

    case status(hash) do
      :waiting ->
        receive do
          :agent_sign_in -> status(hash)
        after
          ms -> status(hash)
        end

      status ->
        status
    end
  after
    Phoenix.PubSub.unsubscribe(Wx.PubSub, topic(Accounts.hash_token(token)))
  end

  def wait(_, _), do: :expired

  defp status(hash) do
    case Repo.get_by(Request, token_hash: hash) do
      nil -> :expired
      %{allowed_id: id} when id != nil -> :allowed
      %{denied: true} -> :denied
      %{expires_at: at} -> if DateTime.after?(at, DateTime.utc_now()), do: :waiting, else: :expired
    end
  end

  @doc "Old requests go every night (Wx.DeletedAtSweeper). The tokens they allowed stay."
  def prune, do: Repo.delete_all(from r in Request, where: r.expires_at < ^DateTime.utc_now())
end
