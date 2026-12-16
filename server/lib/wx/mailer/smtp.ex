defmodule Wx.Mailer.SMTP do
  @moduledoc """
  Sends email through a mail server over SMTP, for self-hosted servers
  (`SMTP_HOST` and the settings beside it, docs/self-hosting.md).

  The connection is encrypted and the mail server's certificate is checked, unless
  `SMTP_TLS=none`. A mail server that stops answering is given up on after 30 seconds
  (the library alone waits 20 minutes, and someone may be waiting for a sign-in code).
  """

  use Swoosh.Adapter, required_config: [:relay]

  @timeout 30_000

  @doc """
  The mailer's config from the settings (`get` reads one, nil when it's unset), for
  config/runtime.exs. Raises with plain words when one can't be right.
  """
  def config(get) do
    host = get.("SMTP_HOST")
    port = port(get.("SMTP_PORT"), get.("SMTP_TLS"))
    username = get.("SMTP_USERNAME")
    password = get.("SMTP_PASSWORD")

    if (username == nil) != (password == nil), do: raise("Set both SMTP_USERNAME and SMTP_PASSWORD, or neither.")

    [adapter: __MODULE__, relay: host, port: port, no_mx_lookups: true, retries: 0, hostname: get.("PHX_HOST") || "localhost"] ++
      if(username, do: [auth: :always, username: username, password: password], else: [auth: :never]) ++
      security(get.("SMTP_TLS") || if(port == 465, do: "tls", else: "starttls"), host)
  end

  defp port(nil, "tls"), do: 465
  defp port(nil, _), do: 587

  defp port(text, _) do
    case Integer.parse(text) do
      {port, ""} when port in 1..65_535 -> port
      _ -> raise "SMTP_PORT is a number, like 587."
    end
  end

  # Encrypted after it connects (587), from the start (465), or not at all.
  defp security("starttls", host), do: [ssl: false, tls: :always, tls_options: tls_options(host)]
  defp security("tls", host), do: [ssl: true, tls: :never, sockopts: tls_options(host)]
  defp security("none", _host), do: [ssl: false, tls: :never]
  defp security(_, _host), do: raise("SMTP_TLS is starttls, tls or none.")

  @doc "TLS that checks the certificate: from an authority this machine trusts, and for this name."
  def tls_options(host, trusted \\ :public_key.cacerts_get()) do
    [
      versions: [:"tlsv1.2", :"tlsv1.3"], verify: :verify_peer, cacerts: trusted, depth: 5,
      server_name_indication: String.to_charlist(host),
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]
  end

  @impl true
  def deliver(%Swoosh.Email{} = email, config) do
    {timeout, config} = Keyword.pop(config, :give_up_after, @timeout)

    task =
      Task.async(fn ->
        try do
          Swoosh.Adapters.SMTP.deliver(email, config)
        catch
          kind, reason -> {:error, {kind, reason}}
        end
      end)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      _ -> {:error, :timeout}
    end
  end

  @doc "Why sending failed, in plain words (`Wx.Release.send_test_email/1`)."
  def problem(reason) do
    case cause(reason) do
      :timeout -> "The mail server didn't answer in time. Check SMTP_HOST and SMTP_PORT."
      {:network_failure, {:error, {:tls_alert, _}}} -> problem(:tls_failed)
      {:network_failure, {:error, why}} -> "Couldn't connect to the mail server (#{inspect(why)}). Check SMTP_HOST and SMTP_PORT."
      :auth_failed -> "The mail server refused the name or password. Check SMTP_USERNAME and SMTP_PASSWORD."
      :tls_failed -> "Couldn't make a safe connection to the mail server. Its certificate must be valid for the name in SMTP_HOST."
      {:missing_requirement, :tls} -> "The mail server doesn't offer encryption on this port. Try SMTP_TLS=tls with port 465."
      {:missing_requirement, :auth} -> "The mail server doesn't take a name and password on this port."
      text when is_binary(text) -> "The mail server said: #{String.trim(text)}"
      other -> "The mail server said: #{inspect(other)}"
    end
  end

  # The library wraps the cause: {:retries_exceeded, {:temporary_failure, host, cause}} and others.
  defp cause({wrapper, inner}) when wrapper in [:retries_exceeded, :no_more_hosts, :send], do: cause(inner)
  defp cause({:missing_requirement, _host, what}), do: {:missing_requirement, what}
  defp cause({:network_failure, _host, why}), do: {:network_failure, why}
  defp cause({kind, _host, why}) when kind in [:temporary_failure, :permanent_failure], do: why
  defp cause({kind, why}) when kind in [:temporary_failure, :permanent_failure], do: why
  defp cause(other), do: other
end
