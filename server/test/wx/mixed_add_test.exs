defmodule Wx.MixedAddTest do
  @moduledoc "Smart add in a mixed list matches fixtures/mixed_add.json (shared with WxCore)."
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/mixed_add.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "every case in the shared fixture" do
    {:ok, now, 0} = DateTime.from_iso8601(@fixture["now"])

    for c <- @fixture["cases"] do
      r = Wx.MixedAdd.parse(c["input"], now, 0)
      assert r.kind == c["kind"], "#{inspect(c["input"])}: kind #{r.kind}"
      assert r.title == c["title"], "#{inspect(c["input"])}: title #{inspect(r.title)}"
      assert r.url == c["url"], "#{inspect(c["input"])}: url"
      assert r.page == c["page"], "#{inspect(c["input"])}: page"
      assert r.starred == (c["starred"] || false), "#{inspect(c["input"])}: starred"
      if c["due_date"], do: assert(to_string(r.quick.due_date) == c["due_date"])
    end
  end
end
