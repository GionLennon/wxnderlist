defmodule Wx.MailerSMTPTest do
  @moduledoc "Email over SMTP, sent to a real (small) mail server in the test."
  use ExUnit.Case, async: true
  import Swoosh.Email
  alias Wx.Mailer.SMTP

  defmodule Inbox do
    @moduledoc false
    # The mail server: tells the test what it got. One name and password work.
    @behaviour :gen_smtp_server_session

    def init(_host, _count, _peer, options), do: {:ok, ["mail.example.com"], Map.new(options)}
    def handle_HELO(_name, state), do: {:ok, state}
    def handle_EHLO(_name, extensions, state), do: {:ok, extensions ++ state.offers, state}
    def handle_AUTH(_type, "ann", "right", state), do: {:ok, Map.put(state, :signed_in, true)}
    def handle_AUTH(_type, _name, _password, _state), do: :error
    def handle_MAIL(from, state), do: {:ok, Map.put(state, :from, from)}
    def handle_MAIL_extension(_, state), do: {:ok, state}
    def handle_RCPT("nobody@example.com", state), do: {:error, "550 No such person", state}
    def handle_RCPT(_to, state), do: {:ok, state}
    def handle_RCPT_extension(_, state), do: {:ok, state}

    def handle_DATA(from, to, data, state) do
      send(state.test, {:mail, from, to, data, %{signed_in: state[:signed_in] == true, encrypted: state[:encrypted] == true}})
      {:ok, "got it", state}
    end

    def handle_STARTTLS(state), do: Map.put(state, :encrypted, true)
    def handle_RSET(state), do: state
    def handle_VRFY(_, state), do: {:error, "252 No", state}
    def handle_other(_, _, state), do: {"500 No", state}
    def handle_info(_, state), do: {:noreply, state}
    def handle_error(_, _, state), do: {:ok, state}
    def code_change(_, state, _), do: {:ok, state}
    def terminate(reason, state), do: {:ok, reason, state}
  end

  # A certificate for `name`, from an authority made up here.
  defp certificate(name) do
    key = {:namedCurve, :secp256r1}
    part = fn more -> [key: key, digest: :sha256] ++ more end
    names = {:Extension, {2, 5, 29, 17}, false, [dNSName: String.to_charlist(name)]}
    chain = fn more -> %{root: part.([]), intermediates: [], peer: part.(more)} end
    made = :public_key.pkix_test_data(%{server_chain: chain.(extensions: [names]), client_chain: chain.([])})
    {made.server_config, made.client_config[:cacerts]}
  end

  defp mail_server(opts \\ []) do
    offers = if opts[:auth], do: [{~c"AUTH", ~c"PLAIN LOGIN"}], else: []
    offers = if opts[:tls], do: offers ++ [{~c"STARTTLS", true}], else: offers
    session = [callbackoptions: [test: self(), offers: offers]] ++ if(opts[:tls], do: [tls_options: opts[:tls]], else: [])
    name = :"smtp_#{System.unique_integer([:positive])}"
    protocol = if opts[:ssl], do: :ssl, else: :tcp
    socket = if opts[:ssl], do: opts[:ssl], else: []
    {:ok, _} = :gen_smtp_server.start(name, Inbox, port: 0, protocol: protocol, ranch_opts: %{socket_opts: socket}, sessionoptions: session)
    on_exit(fn -> :gen_smtp_server.stop(name) end)
    :ranch.get_port(name)
  end

  defp config(port, settings), do: SMTP.config(&Map.get(Map.merge(%{"SMTP_HOST" => "localhost", "SMTP_PORT" => "#{port}"}, settings), &1))

  defp email(to \\ "jane@example.com"),
    do: new() |> to(to) |> from({"Wxnderlist", "hello@example.com"}) |> subject("Hello") |> text_body("Your code is 123456")

  # The test's own authority in place of this machine's.
  defp trusting(config, authority) do
    Keyword.new(config, fn
      {key, options} when key in [:tls_options, :sockopts] -> {key, Keyword.put(options, :cacerts, authority)}
      other -> other
    end)
  end

  @signed_in %{"SMTP_USERNAME" => "ann", "SMTP_PASSWORD" => "right"}

  test "without encryption, where that's asked for" do
    assert {:ok, _} = SMTP.deliver(email(), config(mail_server(), %{"SMTP_TLS" => "none"}))
    assert_receive {:mail, "hello@example.com", ["jane@example.com"], data, %{encrypted: false, signed_in: false}}
    assert data =~ "Your code is 123456" and data =~ "Subject: Hello"
  end

  test "signs in over STARTTLS" do
    {certificate, authority} = certificate("localhost")
    assert {:ok, _} = SMTP.deliver(email(), mail_server(auth: true, tls: certificate) |> config(@signed_in) |> trusting(authority))
    assert_receive {:mail, _, _, _, %{encrypted: true, signed_in: true}}
  end

  test "encrypted from the start (SMTP_TLS=tls)" do
    {certificate, authority} = certificate("localhost")
    port = mail_server(auth: true, ssl: certificate)
    assert {:ok, _} = SMTP.deliver(email(), port |> config(Map.put(@signed_in, "SMTP_TLS", "tls")) |> trusting(authority))
    assert_receive {:mail, _, _, _, %{signed_in: true}}
  end

  @tag :capture_log
  test "a certificate nobody vouches for, or for another name, gets no mail and no password" do
    {certificate, authority} = certificate("localhost")
    {other_name, other_authority} = certificate("mail.example.org")

    for {certificate, trust} <- [{certificate, & &1}, {other_name, &trusting(&1, other_authority)}],
        {opts, security} <- [{[tls: certificate], "starttls"}, {[ssl: certificate], "tls"}] do
      config = mail_server([auth: true] ++ opts) |> config(Map.put(@signed_in, "SMTP_TLS", security)) |> trust.()
      assert {:error, reason} = SMTP.deliver(email(), config)
      assert SMTP.problem(reason) =~ "certificate must be valid for the name in SMTP_HOST"
    end

    refute_receive {:mail, _, _, _, _}, 50
    assert authority != other_authority
  end

  test "a secure connection that fails for another reason than the certificate says so" do
    # The alert a cPanel Exim server gave: no dummy ChangeCipherSpec before EncryptedExtensions.
    text = ~C"TLS client: In state hello_middlebox_assert at tls_client_connection_1_3.erl:328 generated CLIENT ALERT: Fatal - Unexpected Message\n {unexpected_msg,{internal,{encrypted_extensions,#{sni => {sni,[]}}}}}"
    said = SMTP.problem({:retries_exceeded, {:network_failure, "mail.example.org", {:error, {:tls_alert, {:unexpected_message, text}}}}})
    assert said =~ "The secure connection to the mail server failed (unexpected_message: TLS client: In state hello_middlebox_assert"
    refute said =~ "certificate"
    hostname = {:handshake_failure, ~c"TLS client: In state certify ... {bad_cert,hostname_check_failed}"}
    assert SMTP.problem({:network_failure, "mail.example.org", {:error, {:tls_alert, hostname}}}) =~ "certificate must be valid"
    assert SMTP.problem({:network_failure, "mail.example.org", {:error, {:tls_alert, {:unknown_ca, ~c"…"}}}}) =~ "certificate must be valid"
    # Asked for: such a server doesn't wait for a message it never sends.
    assert SMTP.tls_options("mail.example.org", [])[:middlebox_comp_mode] == false
  end

  test "no encryption on offer: nothing is sent" do
    assert {:error, reason} = SMTP.deliver(email(), config(mail_server(auth: true), @signed_in))
    assert SMTP.problem(reason) =~ "doesn't offer encryption"
    refute_receive {:mail, _, _, _, _}, 50
  end

  test "a wrong password, an address it refuses, and nobody there, in plain words" do
    plain = %{"SMTP_TLS" => "none"}
    assert {:error, reason} = SMTP.deliver(email(), config(mail_server(auth: true), Map.merge(plain, %{"SMTP_USERNAME" => "ann", "SMTP_PASSWORD" => "wrong-one"})))
    assert SMTP.problem(reason) =~ "refused the name or password"
    refute inspect(reason) =~ "wrong-one"

    assert {:error, reason} = SMTP.deliver(email("nobody@example.com"), config(mail_server(), plain))
    assert SMTP.problem(reason) =~ "No such person"

    {:ok, socket} = :gen_tcp.listen(0, [])
    {:ok, port} = :inet.port(socket)
    :gen_tcp.close(socket)
    assert {:error, reason} = SMTP.deliver(email(), config(port, plain))
    assert SMTP.problem(reason) =~ "Couldn't connect to the mail server (:econnrefused)"
  end

  test "a mail server that goes quiet is given up on" do
    {:ok, socket} = :gen_tcp.listen(0, [])
    {:ok, port} = :inet.port(socket)
    assert {:error, :timeout} = SMTP.deliver(email(), config(port, %{"SMTP_TLS" => "none"}) ++ [give_up_after: 100])
    assert SMTP.problem(:timeout) =~ "didn't answer in time"
  end

  test "the settings" do
    of = fn settings -> SMTP.config(&Map.get(Map.put(settings, "SMTP_HOST", "smtp.example.com"), &1)) end

    assert %{relay: "smtp.example.com", port: 587, tls: :always, ssl: false, auth: :never} = Map.new(of.(%{}))
    assert of.(%{})[:tls_options][:verify] == :verify_peer
    assert of.(%{"SMTP_PORT" => "465"})[:ssl] and of.(%{"SMTP_PORT" => "465"})[:sockopts][:verify] == :verify_peer
    assert of.(%{"SMTP_TLS" => "tls"})[:port] == 465
    assert_raise RuntimeError, ~r/both SMTP_USERNAME and SMTP_PASSWORD/, fn -> of.(%{"SMTP_USERNAME" => "ann"}) end
    assert_raise RuntimeError, ~r/SMTP_PORT is a number/, fn -> of.(%{"SMTP_PORT" => "smtp"}) end
    assert_raise RuntimeError, ~r/SMTP_TLS is/, fn -> of.(%{"SMTP_TLS" => "ssl"}) end
  end
end
