defmodule Wx.FractionalIndex do
  @moduledoc """
  Fractional indexing: string keys that sort between their neighbours.

  Same algorithm as WxCore's `FractionalIndex`, checked against
  `fixtures/fractional_index.json`. Keys compare bytewise, so Postgres
  columns holding them use `COLLATE "C"`.
  """

  @digits "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
  @base byte_size(@digits)
  @smallest_integer "A" <> String.duplicate("0", 26)

  @doc "A key after `a` and before `b`; either may be nil."
  def key_between(a, b) do
    with :ok <- validate(a), :ok <- validate(b), :ok <- check_order(a, b) do
      {:ok, between(a, b)}
    end
  catch
    {:invalid, reason} -> {:error, reason}
  end

  def key_between!(a, b) do
    case key_between(a, b) do
      {:ok, key} -> key
      {:error, reason} -> raise ArgumentError, reason
    end
  end

  @doc "True for a well-formed key."
  # Longer keys than `position_length` can't be indexed (Postgres refuses an index row past
  # about 2.7 KB, a 500), and nothing near that long comes from ordering by hand (docs/limits.md).
  def valid?(key) when is_binary(key) do
    byte_size(key) <= Wx.Limits.get(:position_length) and validate(key) == :ok
  catch
    {:invalid, _} -> false
  end

  def valid?(_), do: false

  defp check_order(a, b) when is_binary(a) and is_binary(b) and a >= b,
    do: {:error, "#{a} is not before #{b}"}

  defp check_order(_, _), do: :ok

  defp between(nil, nil), do: "a0"

  defp between(nil, b) do
    ib = integer_part(b)
    fb = binary_part(b, byte_size(ib), byte_size(b) - byte_size(ib))

    cond do
      ib == @smallest_integer -> ib <> midpoint("", fb)
      ib < b -> ib
      true -> decrement(ib) || throw({:invalid, "cannot go before #{b}"})
    end
  end

  defp between(a, nil) do
    ia = integer_part(a)
    fa = binary_part(a, byte_size(ia), byte_size(a) - byte_size(ia))
    increment(ia) || ia <> midpoint(fa, nil)
  end

  defp between(a, b) do
    ia = integer_part(a)
    fa = binary_part(a, byte_size(ia), byte_size(a) - byte_size(ia))
    ib = integer_part(b)
    fb = binary_part(b, byte_size(ib), byte_size(b) - byte_size(ib))

    if ia == ib do
      ia <> midpoint(fa, fb)
    else
      i = increment(ia) || throw({:invalid, "cannot go after #{a}"})
      if i < b, do: i, else: ia <> midpoint(fa, nil)
    end
  end

  defp validate(nil), do: :ok

  defp validate(key) when is_binary(key) do
    if key == @smallest_integer, do: throw({:invalid, "invalid key #{key}"})
    i = integer_part(key)
    for <<c <- key>>, do: digit_index(c)

    if byte_size(key) > byte_size(i) and :binary.last(key) == ?0,
      do: throw({:invalid, "trailing zero in #{key}"})

    :ok
  end

  defp validate(_), do: throw({:invalid, "key must be a string"})

  defp integer_length(h) when h in ?a..?z, do: h - ?a + 2
  defp integer_length(h) when h in ?A..?Z, do: ?Z - h + 2
  defp integer_length(h), do: throw({:invalid, "invalid head #{<<h>>}"})

  defp integer_part(""), do: throw({:invalid, "empty key"})

  defp integer_part(<<h, _::binary>> = key) do
    len = integer_length(h)
    if len > byte_size(key), do: throw({:invalid, "invalid key #{key}"})
    binary_part(key, 0, len)
  end

  defp digit_index(c) do
    case :binary.match(@digits, <<c>>) do
      {i, 1} -> i
      :nomatch -> throw({:invalid, "invalid digit #{<<c>>}"})
    end
  end

  defp digit_at(i), do: binary_part(@digits, i, 1)

  defp midpoint(a, b) do
    if is_binary(b) and a >= b, do: throw({:invalid, "#{a} is not before #{b}"})
    if ends_with_zero?(a) or ends_with_zero?(b), do: throw({:invalid, "trailing zero"})

    n = if is_binary(b), do: common_prefix_length(a, b, 0), else: 0

    if n > 0 do
      binary_part(b, 0, n) <>
        midpoint(drop(a, n), binary_part(b, n, byte_size(b) - n))
    else
      digit_a = if a == "", do: 0, else: digit_index(:binary.first(a))
      digit_b = if is_binary(b), do: digit_index(:binary.first(b)), else: @base

      cond do
        digit_b - digit_a > 1 -> digit_at(div(digit_a + digit_b + 1, 2))
        is_binary(b) and byte_size(b) > 1 -> binary_part(b, 0, 1)
        true -> digit_at(digit_a) <> midpoint(drop(a, 1), nil)
      end
    end
  end

  # Length of the shared prefix, treating missing characters of `a` as "0".
  defp common_prefix_length(a, b, n) when n < byte_size(b) do
    ca = if n < byte_size(a), do: :binary.at(a, n), else: ?0
    if ca == :binary.at(b, n), do: common_prefix_length(a, b, n + 1), else: n
  end

  defp common_prefix_length(_, _, n), do: n

  defp drop(s, n) when byte_size(s) <= n, do: ""
  defp drop(s, n), do: binary_part(s, n, byte_size(s) - n)

  defp ends_with_zero?(s) when is_binary(s) and s != "", do: :binary.last(s) == ?0
  defp ends_with_zero?(_), do: false

  defp increment(<<head, rest::binary>>) do
    case bump_digits(:binary.bin_to_list(rest), 1) do
      {:ok, digits} ->
        <<head>> <> List.to_string(digits)

      {:carry, digits} ->
        cond do
          head == ?Z -> "a0"
          head == ?z -> nil
          head + 1 > ?a -> <<head + 1>> <> List.to_string(digits) <> "0"
          true -> <<head + 1>> <> List.to_string(Enum.drop(digits, -1))
        end
    end
  end

  defp decrement(<<head, rest::binary>>) do
    top = :binary.last(@digits)

    case bump_digits(:binary.bin_to_list(rest), -1) do
      {:ok, digits} ->
        <<head>> <> List.to_string(digits)

      {:carry, digits} ->
        cond do
          head == ?a -> <<?Z, top>>
          head == ?A -> nil
          head - 1 < ?Z -> <<head - 1>> <> List.to_string(digits) <> <<top>>
          true -> <<head - 1>> <> List.to_string(Enum.drop(digits, -1))
        end
    end
  end

  # Adds +1 or -1 to a base-62 digit list, from the right.
  defp bump_digits(digits, delta) do
    {result, carry} =
      digits
      |> Enum.reverse()
      |> Enum.map_reduce(true, fn
        c, true ->
          d = digit_index(c) + delta

          cond do
            d == @base -> {?0, true}
            d == -1 -> {:binary.last(@digits), true}
            true -> {:binary.at(@digits, d), false}
          end

        c, false ->
          {c, false}
      end)

    {if(carry, do: :carry, else: :ok), Enum.reverse(result)}
  end
end
