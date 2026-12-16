defmodule Wx.UUIDv7 do
  @moduledoc """
  UUIDv7: 48-bit Unix millisecond timestamp, version 7, variant, random bits.

  Clients generate ids for what they create. The server generates them only
  for rows it creates itself (seeds, repeating to-dos, tokens).
  """

  @doc "Returns a new UUIDv7 as a lowercase hyphenated string."
  def generate do
    ms = System.system_time(:millisecond)
    <<rand_a::12, rand_b::62, _::6>> = :crypto.strong_rand_bytes(10)
    raw = <<ms::48, 7::4, rand_a::12, 2::2, rand_b::62>>
    Ecto.UUID.load!(raw)
  end

  @doc "The time in a UUIDv7 (its first 48 bits, milliseconds); the epoch for anything else."
  def timestamp(id) do
    case Ecto.UUID.dump(id) do
      {:ok, <<ms::48, 7::4, _::bitstring>>} -> DateTime.from_unix!(ms, :millisecond)
      _ -> ~U[1970-01-01 00:00:00.000Z]
    end
  end

  @doc "True when the string is a well-formed UUID (any version)."
  def valid?(value) when is_binary(value), do: match?({:ok, _}, Ecto.UUID.cast(value))
  def valid?(_), do: false
end
