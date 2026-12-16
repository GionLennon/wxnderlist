defmodule WxWeb.RatesApiTest do
  @moduledoc "Rate limits over HTTP: 429 with a plain message and retry_after (Wx.Rates)."
  use WxWeb.ConnCase, async: true

  import Wx.SyncHelpers

  defp network, do: {10, :rand.uniform(255), :rand.uniform(255), :rand.uniform(255)}

  test "too many sign-in emails from one network", %{conn: conn} do
    net = network()
    :ok = Wx.Rates.check(:sign_in_email, [network: net], amount: Wx.Rates.all().sign_in_email.network.max)

    body = %{conn | remote_ip: net} |> post("/api/sign_in", %{"email" => "someone-#{Wx.UUIDv7.generate()}@example.com"}) |> json_response(429)
    assert %{"error" => "rate_limited", "message" => "Too many sign-in emails. Try again " <> _, "retry_after" => wait} = body
    assert wait > 0
  end

  test "too many new to-dos, through the API" do
    ann = user!("ann")
    list = list!(ann, "Trip")
    :ok = Wx.Rates.check(:task, [person: ann.id], amount: Wx.Rates.all().task.person.max)

    body =
      build_conn()
      |> put_req_header("authorization", "Bearer #{Wx.Accounts.issue_token(ann)}")
      |> post("/api/v1/tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => "Socks"})
      |> json_response(429)

    assert %{"error" => "rate_limited", "message" => "Too many new to-dos at once." <> _, "retry_after" => _} = body
  end
end
