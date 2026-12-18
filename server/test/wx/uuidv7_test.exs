defmodule Wx.UUIDv7Test do
  use ExUnit.Case, async: true
  alias Wx.UUIDv7

  @ms 1_797_000_000_000

  test "ids made in the same millisecond sort by when they were made" do
    ids = for microsecond <- 0..999, do: UUIDv7.generate(@ms * 1_000_000 + microsecond * 1000)
    assert ids == Enum.sort(ids)
    assert Enum.all?(ids, &(DateTime.to_unix(UUIDv7.timestamp(&1), :millisecond) == @ms))
  end

  test "an id is a version 7 UUID of now, and no two are the same at the same moment" do
    before = System.system_time(:millisecond)
    id = UUIDv7.generate()
    assert UUIDv7.valid?(id) and String.at(id, 14) == "7" and String.at(id, 19) in ~w(8 9 a b)
    assert DateTime.to_unix(UUIDv7.timestamp(id), :millisecond) in before..System.system_time(:millisecond)
    same = for _ <- 1..1000, do: UUIDv7.generate(@ms * 1_000_000)
    assert length(Enum.uniq(same)) == 1000
  end
end
