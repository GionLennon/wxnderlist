defmodule Wx.TestEmailTest do
  # Changes the mailer's config for a moment: not async.
  use ExUnit.Case, async: false
  import Swoosh.TestAssertions
  import ExUnit.CaptureIO

  defp with_mailer(config) do
    mailer = Application.get_env(:wxnderlist, Wx.Mailer)
    Application.put_env(:wxnderlist, Wx.Mailer, config)
    on_exit(fn -> Application.put_env(:wxnderlist, Wx.Mailer, mailer) end)
  end

  defp with_cloudflare(status, errors) do
    Req.Test.stub(__MODULE__, fn conn ->
      conn |> Plug.Conn.put_status(status) |> Req.Test.json(%{"success" => false, "errors" => errors, "result" => nil})
    end)

    with_mailer(adapter: Wx.Mailer.Cloudflare, account_id: "acct", api_token: "secret-key", req_options: [plug: {Req.Test, __MODULE__}])
  end

  test "Wx.Release.send_test_email sends one email and says so" do
    output = capture_io(fn -> assert Wx.Release.send_test_email("jane@example.com") == :ok end)

    assert output =~ "Sent a test email to jane@example.com"
    assert_email_sent(to: "jane@example.com", subject: "Wxnderlist test email")
  end

  test "without an email service it says which settings to add" do
    with_mailer(adapter: Swoosh.Adapters.Logger, level: :info)
    output = capture_io(fn -> assert {:error, :not_set_up} = Wx.Release.send_test_email("jane@example.com") end)

    for setting <- ~w(MAIL_FROM POSTMARK_API_KEY CLOUDFLARE_EMAIL_TOKEN CLOUDFLARE_ACCOUNT_ID SMTP_HOST), do: assert(output =~ setting)
  end

  @tag :capture_log
  test "a wrong key and a sender that isn't allowed are said in plain words, never with the key" do
    with_cloudflare(401, [%{"code" => 10000, "message" => "Authentication error"}])
    output = capture_io(fn -> assert {:error, _} = Wx.Release.send_test_email("jane@example.com") end)
    assert output =~ "Cloudflare says the key is wrong."
    refute output =~ "secret-key"

    with_cloudflare(403, [%{"code" => 10204, "message" => "sender domain not configured"}])
    output = capture_io(fn -> assert {:error, _} = Wx.Release.send_test_email("jane@example.com") end)
    assert output =~ "Cloudflare said: sender domain not configured"
    assert output =~ "Emails are sent from "
    refute output =~ "secret-key"
  end

  test "Postmark's message is passed on" do
    assert Wx.Release.mail_problem({422, %{"ErrorCode" => 400, "Message" => "The 'From' address isn't a Sender Signature."}}) =~
             "said: The 'From' address isn't a Sender Signature."
  end
end
