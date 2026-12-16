defmodule Wx.Mailer.Cloudflare do
  @moduledoc """
  A Swoosh adapter for Cloudflare Email Service (Email Sending): one HTTPS
  request per email to

      POST https://api.cloudflare.com/client/v4/accounts/{account_id}/email/sending/send

  Config: `account_id`, `api_token` (a Cloudflare API token with the
  "Email Sending: Edit" permission). The sending address must be on a domain
  onboarded in Email Sending. `req_options` is merged into the request (tests
  use it to stub the API).

  Docs: https://developers.cloudflare.com/email-service/api/send-emails/rest-api/
  """
  use Swoosh.Adapter, required_config: [:account_id, :api_token]

  @base_url "https://api.cloudflare.com/client/v4"

  @impl true
  def deliver(%Swoosh.Email{} = email, config) do
    options =
      [
        method: :post,
        url: "#{@base_url}/accounts/#{config[:account_id]}/email/sending/send",
        auth: {:bearer, config[:api_token]},
        json: body(email),
        retry: false
      ]
      |> Keyword.merge(config[:req_options] || [])

    case Req.request(options) do
      {:ok, %Req.Response{status: 200, body: %{"success" => true, "result" => result}}} ->
        {:ok, %{id: result["message_id"]}}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, {status, errors(body)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc false
  def body(%Swoosh.Email{} = email) do
    %{
      from: address(email.from),
      to: Enum.map(email.to, &address/1),
      subject: email.subject
    }
    |> put(:cc, Enum.map(email.cc, &elem(&1, 1)))
    |> put(:bcc, Enum.map(email.bcc, &elem(&1, 1)))
    |> put(:reply_to, email.reply_to && elem(email.reply_to, 1))
    |> put(:html, email.html_body)
    |> put(:text, email.text_body)
    |> put(:headers, email.headers)
  end

  defp address({"", address}), do: address
  defp address({nil, address}), do: address
  defp address({name, address}), do: %{address: address, name: name}

  # Leave out empty fields rather than send nulls.
  defp put(body, _key, value) when value in [nil, [], %{}, ""], do: body
  defp put(body, key, value), do: Map.put(body, key, value)

  defp errors(%{"errors" => errors}) when is_list(errors), do: errors
  defp errors(body), do: body
end
