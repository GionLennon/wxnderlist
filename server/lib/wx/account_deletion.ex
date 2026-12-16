defmodule Wx.AccountDeletion do
  @moduledoc """
  Deleting an account takes a code from your email, so a device left signed in
  (or a stolen token) can't delete it. `start/1` emails a 6-digit code;
  `finish/2` checks it and deletes the account (`Wx.Accounts.delete_account/1`).

  Same rules as sign-in codes (`Wx.SignIn`): 15 minutes, 5 wrong tries burns
  the code, at most 5 codes an hour, stored hashed. They live in their own table,
  so a sign-in code can't delete an account and a deletion code can't sign in.
  """

  import Ecto.Query
  alias Wx.{Repo, User}

  @ttl_minutes 15
  @max_attempts 5
  @max_per_hour 5

  defmodule Request do
    @moduledoc false
    use Ecto.Schema
    @primary_key {:id, :binary_id, autogenerate: false}
    schema "account_deletion_requests" do
      field :user_id, :binary_id
      field :code_hash, :binary
      field :attempts, :integer, default: 0
      field :expires_at, :utc_datetime_usec
      field :used_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, inserted_at: :created_at, updated_at: false)
    end
  end

  @doc "Emails a code to confirm deleting the account. Returns `{:ok, %{code: code}}` (the code only matters to tests and dev)."
  def start(%User{email: email} = user) when is_binary(email) do
    with :ok <- Wx.People.may_leave(user), do: send_code(user)
  end

  def start(%User{}), do: {:error, {:invalid, "This account has no email to send a code to."}}

  defp send_code(user) do
    if recent_count(user) >= @max_per_hour do
      {:error, :rate_limited}
    else
      code = Wx.SignIn.code()

      Repo.insert!(%Request{
        id: Wx.UUIDv7.generate(),
        user_id: user.id,
        code_hash: hash(code),
        expires_at: DateTime.add(DateTime.utc_now(), @ttl_minutes * 60)
      })

      unless Wx.Guests.guest?(user), do: user |> Wx.Emails.delete_account(code) |> Wx.Mailer.send("delete_account")
      {:ok, %{code: code}}
    end
  end

  @doc "Deletes the account if `code` is the latest unexpired one emailed for it."
  def finish(%User{} = user, code) when is_binary(code) do
    code = String.replace(code, ~r/\s/, "")

    Repo.transaction(fn ->
      request =
        Request
        |> where([r], r.user_id == ^user.id and is_nil(r.used_at) and r.expires_at > ^DateTime.utc_now() and r.attempts < @max_attempts)
        |> order_by(desc: :created_at)
        |> limit(1)
        |> lock("FOR NO KEY UPDATE")
        |> Repo.one()

      cond do
        is_nil(request) ->
          Repo.rollback(:expired)

        not Plug.Crypto.secure_compare(request.code_hash, hash(code)) ->
          Repo.update_all(where(Request, id: ^request.id), inc: [attempts: 1])
          {:wrong_code, @max_attempts - request.attempts - 1}

        true ->
          Repo.update_all(where(Request, id: ^request.id), set: [used_at: DateTime.utc_now()])
          :ok
      end
    end)
    |> case do
      {:ok, :ok} -> Wx.Accounts.delete_account(user)
      {:ok, {:wrong_code, left}} -> {:error, {:wrong_code, left}}
      {:error, :expired} -> {:error, :expired}
    end
  end

  def finish(%User{}, _), do: {:error, {:invalid, "Enter the code from your email."}}

  defp recent_count(user) do
    since = DateTime.add(DateTime.utc_now(), -3600)
    Request |> where([r], r.user_id == ^user.id and r.created_at > ^since) |> Repo.aggregate(:count)
  end

  defp hash(value), do: :crypto.hash(:sha256, value)
end
