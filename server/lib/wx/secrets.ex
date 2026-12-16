defmodule Wx.Secrets do
  @moduledoc """
  Secrets at rest. Device tokens and secret URLs are kept only as SHA-256
  hashes (`hash/1`). A secret the server must be able to show again, like an
  invite link (its owner copies it from the Share panel), is also kept
  encrypted (`encrypt/2`, `decrypt/2`), with
  a key derived from the endpoint's `secret_key_base` and a purpose name.
  Changing `secret_key_base` makes encrypted secrets unreadable (they must be
  made again); hashes keep working.
  """

  @doc "The SHA-256 of a secret, for looking it up."
  def hash(secret) when is_binary(secret), do: :crypto.hash(:sha256, secret)

  @doc "Encrypts a secret for one purpose (\"invite link\")."
  def encrypt(secret, purpose) when is_binary(secret) do
    {key, sign} = keys(purpose)
    Plug.Crypto.MessageEncryptor.encrypt(secret, key, sign)
  end

  @doc "`{:ok, secret}`, or `{:error, :unreadable}` (wrong key, or nothing stored)."
  def decrypt(nil, _purpose), do: {:error, :unreadable}

  def decrypt(data, purpose) do
    {key, sign} = keys(purpose)

    case Plug.Crypto.MessageEncryptor.decrypt(data, key, sign) do
      {:ok, secret} -> {:ok, secret}
      :error -> {:error, :unreadable}
    end
  end

  @doc """
  A new secret from another, the same each time: only this server can work it out
  (and not once `secret_key_base` changes). 43 URL-safe characters.
  """
  def derive(secret, purpose) when is_binary(secret) do
    :crypto.mac(:hmac, :sha256, Plug.Crypto.KeyGenerator.generate(secret_key_base(), purpose), secret) |> Base.url_encode64(padding: false)
  end

  defp keys(purpose) do
    base = secret_key_base()
    {Plug.Crypto.KeyGenerator.generate(base, purpose), Plug.Crypto.KeyGenerator.generate(base, purpose <> " sign")}
  end

  # From the endpoint's config: also works where the endpoint isn't running (migrations).
  defp secret_key_base do
    Application.get_env(:wxnderlist, WxWeb.Endpoint)[:secret_key_base] || WxWeb.Endpoint.config(:secret_key_base)
  end
end
