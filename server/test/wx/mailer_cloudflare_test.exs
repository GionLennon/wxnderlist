defmodule Wx.Mailer.CloudflareTest do
  use ExUnit.Case, async: true
  import Swoosh.Email

  alias Wx.Mailer.Cloudflare

  defp config, do: [account_id: "acct123", api_token: "tok", req_options: [plug: {Req.Test, __MODULE__}]]

  defp email do
    new()
    |> from({"Wxnderlist", "hello@wxnderlist.app"})
    |> to("jane@example.com")
    |> subject("Your sign-in code")
    |> text_body("123456")
    |> html_body("<p>123456</p>")
  end

  test "sends one request in Cloudflare's shape, with the token" do
    Req.Test.stub(__MODULE__, fn conn ->
      assert conn.method == "POST"
      assert conn.request_path == "/client/v4/accounts/acct123/email/sending/send"
      assert Plug.Conn.get_req_header(conn, "authorization") == ["Bearer tok"]
      {:ok, raw, conn} = Plug.Conn.read_body(conn)

      assert Jason.decode!(raw) == %{
               "from" => %{"address" => "hello@wxnderlist.app", "name" => "Wxnderlist"},
               "to" => ["jane@example.com"],
               "subject" => "Your sign-in code",
               "text" => "123456",
               "html" => "<p>123456</p>"
             }

      Req.Test.json(conn, %{"success" => true, "errors" => [], "result" => %{"message_id" => "<m1@cf>"}})
    end)

    assert Cloudflare.deliver(email(), config()) == {:ok, %{id: "<m1@cf>"}}
  end

  test "named recipients, cc, bcc and reply-to" do
    body =
      email()
      |> to({"Bob", "bob@example.com"})
      |> cc("c@example.com")
      |> bcc({"Archive", "a@example.com"})
      |> reply_to("support@wxnderlist.app")
      |> Cloudflare.body()

    assert body.to == [%{address: "bob@example.com", name: "Bob"}, "jane@example.com"]
    assert body.cc == ["c@example.com"]
    assert body.bcc == ["a@example.com"]
    assert body.reply_to == "support@wxnderlist.app"
  end

  test "Cloudflare's errors come back as {:error, {status, errors}}" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn
      |> Plug.Conn.put_status(403)
      |> Req.Test.json(%{"success" => false, "errors" => [%{"code" => 10204, "message" => "sender domain not configured"}], "result" => nil})
    end)

    assert {:error, {403, [%{"code" => 10204}]}} = Cloudflare.deliver(email(), config())
  end
end
