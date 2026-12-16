defmodule Wx.FractionalIndexTest do
  use ExUnit.Case, async: true

  alias Wx.FractionalIndex

  @fixture Path.expand("../../../fixtures/fractional_index.json", __DIR__)

  test "matches the shared fixtures" do
    %{"cases" => cases} = @fixture |> File.read!() |> Jason.decode!()

    for %{"a" => a, "b" => b, "expected" => expected} <- cases do
      result =
        case FractionalIndex.key_between(a, b) do
          {:ok, key} -> key
          {:error, _} -> nil
        end

      assert result == expected, "between(#{inspect(a)}, #{inspect(b)})"
    end
  end

  test "repeated inserts after the first key stay sorted and unique" do
    keys =
      Enum.reduce(1..200, [FractionalIndex.key_between!(nil, nil)], fn _, [first | rest] ->
        next = List.first(rest)
        [first, FractionalIndex.key_between!(first, next) | rest]
      end)

    assert keys == Enum.sort(keys)
    assert length(Enum.uniq(keys)) == length(keys)
  end
end
