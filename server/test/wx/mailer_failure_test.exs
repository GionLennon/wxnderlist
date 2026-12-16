defmodule Wx.MailerFailureTest do
  use ExUnit.Case, async: true

  test "a failed email's reason never names the address it went to, or any other" do
    email = Swoosh.Email.new(to: "Robin <robin@example.com>", subject: "Sam invited you to Secret plans")
    reason = {422, [%{"message" => "robin@example.com bounced; also cc sam.o@mail.example.org"}]}

    text = Wx.Mailer.failure_reason(reason, email)

    refute text =~ "robin@example.com"
    refute text =~ "sam.o@mail.example.org"
    refute text =~ "Secret plans"
    assert text =~ "<address> bounced"
    assert text =~ "422"
  end
end
