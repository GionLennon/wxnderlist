defmodule Wx.DiagnosticsTest do
  @moduledoc "Diagnostic reports (Wx.Diagnostics, docs/diagnostics.md): the app's text, emailed to support with a code."
  use WxWeb.ConnCase, async: true

  import Wx.SyncHelpers
  import Swoosh.TestAssertions
  alias Wx.Api.Router

  @fixture Path.expand("../../../fixtures/diagnostic_report.json", __DIR__) |> File.read!() |> Jason.decode!()

  defp send_report(user, params), do: Router.request("POST", "diagnostics", params, user)

  test "the report is emailed to support with Reply-To the person, and they get its code and where to write" do
    ann = user!("ann")
    text = @fixture["text"]

    # The address is this server's own (SUPPORT_EMAIL), for the app to show beside the code.
    assert {:ok, %{code: "D-" <> rest = code, support_email: "support@wxnderlist.test"}} = send_report(ann, %{"text" => text})
    assert rest =~ ~r/^[ACDEFGHJKMNPQRTUVWXY34679]{4}$/

    assert_email_sent(fn email ->
      assert email.to == [{"", "support@wxnderlist.test"}]
      assert email.reply_to == {"ann", ann.email}
      assert email.subject == "Diagnostic report #{code}"
      assert email.text_body =~ "From: ann <#{ann.email}> (person, id #{ann.id})"
      # The app's text whole, as it was shown to them.
      assert String.contains?(email.text_body, text)
    end)
  end

  test "over HTTP with the device token: POST /api/diagnostics", %{conn: conn} do
    ann = user!("ann")
    token = Wx.Accounts.issue_token(ann)
    body = conn |> put_req_header("authorization", "Bearer #{token}") |> post("/api/diagnostics", %{text: "Sync: idle"}) |> json_response(200)
    assert %{"code" => "D-" <> _, "support_email" => "support@wxnderlist.test"} = body
    assert_email_sent(subject: "Diagnostic report #{body["code"]}")

    assert %{"error" => "unauthorized"} = build_conn() |> post("/api/diagnostics", %{text: "x"}) |> json_response(401)
  end

  test "codes are D- and 4 of an alphabet without look-alikes" do
    codes = for _ <- 1..500, do: Wx.Diagnostics.code()
    assert Enum.all?(codes, &(&1 =~ ~r/^D-[ACDEFGHJKMNPQRTUVWXY34679]{4}$/))
    assert length(Enum.uniq(codes)) > 400
  end

  test "empty, too long or not text: refused, nothing sent" do
    ann = user!("ann")
    max = Wx.Limits.get(:diagnostic_report_bytes)
    assert max == 32_000

    assert {:error, 422, %{message: "There's no report to send."}} = send_report(ann, %{"text" => "  \n"})
    assert {:error, 422, %{message: "There's no report to send."}} = send_report(ann, %{})
    assert {:error, 422, %{message: "That report is too long (at most 32 KB)."}} = send_report(ann, %{"text" => String.duplicate("x", max + 1)})
    assert {:error, 422, %{message: "That report isn't text."}} = send_report(ann, %{"text" => <<0xFF, 0xFE>>})
    refute_email_sent()

    assert {:ok, %{code: _}} = send_report(ann, %{"text" => String.duplicate("x", max)})
  end

  test "a guest's report has no Reply-To (their address is made up)" do
    {:ok, guest} = Wx.Accounts.create_user(%{name: "Guest", email: "g-#{System.unique_integer([:positive])}@guests.wxnderlist.invalid"})
    assert {:ok, %{code: _}} = send_report(guest, %{"text" => "Sync: idle"})
    assert_email_sent(fn email -> assert email.reply_to == nil end)
  end

  test "5 an hour per person (rate limit `diagnostic`)" do
    ann = user!("ann")
    assert Wx.Rates.all().diagnostic.person.max == 5
    for _ <- 1..5, do: assert({:ok, _} = send_report(ann, %{"text" => "Sync: idle"}))

    assert {:error, 429, %{error: "rate_limited", message: "Too many diagnostic reports at once. Try again " <> _}} =
             send_report(ann, %{"text" => "Sync: idle"})

    # Someone else isn't held back.
    assert {:ok, _} = send_report(user!("bob"), %{"text" => "Sync: idle"})
  end
end

defmodule Wx.DiagnosticsNoSupportTest do
  use Wx.DataCase, async: false

  import Wx.SyncHelpers
  import Swoosh.TestAssertions
  import ExUnit.CaptureLog

  test "without SUPPORT_EMAIL it says so (503) and logs only the code and who, never the text" do
    address = Application.get_env(:wxnderlist, :support_email)
    Application.delete_env(:wxnderlist, :support_email)
    on_exit(fn -> Application.put_env(:wxnderlist, :support_email, address) end)
    ann = user!("ann")

    log =
      capture_log(fn ->
        assert {:error, 503, %{error: "no_support_address", message: "This server doesn't take diagnostic reports."} = body} =
                 Wx.Api.Router.call("POST", "diagnostics", %{"text" => "Theme: secret words"}, ann)

        # No address to give: the app says to send it to whoever runs the server.
        refute Map.has_key?(body, :support_email)
      end)

    assert log =~ ~r/diagnostic report D-\w{4} from #{ann.id} not emailed: no SUPPORT_EMAIL/
    refute log =~ "secret words"
    refute_email_sent()
  end
end
