defmodule Wx.Diagnostics do
  @moduledoc """
  Diagnostic reports (docs/diagnostics.md): the apps' Help ▸ Send Diagnostic Report… (Mac)
  and Settings ▸ Send Diagnostic Report (iPhone) post the report's text (`POST /diagnostics`,
  over the socket or `/api/diagnostics`). It's emailed to whoever runs the server
  (`SUPPORT_EMAIL`, `Wx.Reports.support_email/0`) with Reply-To the person, and they're
  given a code ("D-7KQ3") to mention when they write. Nothing is stored.

  The text is the app's (WxCore's `DiagnosticReport`): counts and facts, never titles or
  names. At most `diagnostic_report_bytes` (fixtures/limits.json); `diagnostic` in
  fixtures/rates.json limits how often.
  """

  require Logger
  alias Wx.User

  # No 0/O, 1/I/L, 5/S, 2/Z, 8/B: read aloud or retyped, a code can't be mistaken.
  @alphabet ~c"ACDEFGHJKMNPQRTUVWXY34679"

  @doc "A new code: D- and 4 characters of an unambiguous alphabet."
  def code, do: "D-" <> for(_ <- 1..4, into: "", do: <<Enum.random(@alphabet)>>)

  @doc """
  Emails the report. `{:ok, %{code: code, support_email: address}}`, or an error: too long or
  empty (`{:invalid, _}`), a server with no support address (503), the email failed (502, with
  `support_email`, so the app can say where to send it by hand).
  """
  def send(%User{} = user, params) do
    text = Map.get(params, "text")

    cond do
      not is_binary(text) or String.trim(text) == "" ->
        {:error, {:invalid, "There's no report to send."}}

      byte_size(text) > Wx.Limits.get(:diagnostic_report_bytes) ->
        {:error, {:invalid, "That report is too long (at most #{div(Wx.Limits.get(:diagnostic_report_bytes), 1000)} KB)."}}

      not String.valid?(text) ->
        {:error, {:invalid, "That report isn't text."}}

      true ->
        deliver(user, text)
    end
  end

  defp deliver(user, text) do
    code = code()

    case Wx.Reports.support_email() do
      nil ->
        Logger.warning("diagnostic report #{code} from #{user.id} not emailed: no SUPPORT_EMAIL")

        {:error, 503,
         %{error: "no_support_address", message: "This server doesn't take diagnostic reports."}}

      # The apps say where to write (this server's address, never ours): with the code, or to send it by hand.
      address ->
        case user |> email(address, code, text) |> Wx.Mailer.send("diagnostic") do
          {:ok, _} -> {:ok, %{code: code, support_email: address}}
          {:error, _} -> {:error, 502, %{error: "not_sent", message: "Couldn't send it just now. Try again later.", support_email: address}}
        end
    end
  end

  @doc false
  def email(%User{} = user, address, code, text) do
    import Swoosh.Email

    email =
      new()
      |> to(address)
      |> from(Application.get_env(:wxnderlist, :mail_from))
      |> subject("Diagnostic report #{code}")
      |> text_body("""
      Diagnostic report #{code}

      From: #{user.name} <#{user.email}> (#{user.kind}, id #{user.id}#{if user.owner_id, do: ", owned by #{user.owner_id}", else: ""})
      Received: #{DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()}
      Server: #{Wx.Emails.url("/")}

      #{text}
      """)

    # Reply goes to them (not a guest's made-up address).
    if is_binary(user.email) and not String.ends_with?(user.email, ".invalid"),
      do: reply_to(email, {user.name || "", user.email}),
      else: email
  end
end
