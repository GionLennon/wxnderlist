defmodule Wx.Push.JWT do
  @moduledoc "ES256 JWTs (APNs provider tokens), with nothing but `:crypto`."

  @doc "Signs `claims` with a raw P-256 private key (32 bytes)."
  def sign(header, claims, private_key) when byte_size(private_key) == 32 do
    input = b64(Jason.encode!(header)) <> "." <> b64(Jason.encode!(claims))
    der = :crypto.sign(:ecdsa, :sha256, input, [private_key, :prime256v1])
    {:"ECDSA-Sig-Value", r, s} = :public_key.der_decode(:"ECDSA-Sig-Value", der)
    input <> "." <> b64(<<r::unsigned-big-256, s::unsigned-big-256>>)
  end

  @doc "Checks a JWT against a raw (65-byte, uncompressed) public key; returns the claims."
  def verify(jwt, public_key) do
    with [h, c, sig] <- String.split(jwt, "."),
         {:ok, <<r::unsigned-big-256, s::unsigned-big-256>>} <- Base.url_decode64(sig, padding: false),
         der = :public_key.der_encode(:"ECDSA-Sig-Value", {:"ECDSA-Sig-Value", r, s}),
         true <- :crypto.verify(:ecdsa, :sha256, h <> "." <> c, der, [public_key, :prime256v1]),
         {:ok, json} <- Base.url_decode64(c, padding: false) do
      {:ok, Jason.decode!(json)}
    else
      _ -> :error
    end
  end

  @doc "The raw private key from a PEM (an APNs `.p8` file is PKCS#8)."
  def private_key_from_pem(pem) do
    [entry | _] = :public_key.pem_decode(pem)

    case :public_key.pem_entry_decode(entry) do
      {:ECPrivateKey, _, key, _, _, _} -> key
      {:PrivateKeyInfo, _, _, der, _} -> private_key_from_der(der)
      {:PrivateKeyInfo, _, _, der, _, _} -> private_key_from_der(der)
    end
  end

  defp private_key_from_der(der) do
    {:ECPrivateKey, _, key, _, _, _} = :public_key.der_decode(:ECPrivateKey, der)
    key
  end

  def b64(bin), do: Base.url_encode64(bin, padding: false)
end
