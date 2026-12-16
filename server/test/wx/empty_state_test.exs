defmodule Wx.EmptyStateTest do
  use ExUnit.Case, async: true

  test "the Inbox and every smart list have a line; ordinary lists don't" do
    assert Wx.EmptyState.text(:inbox) =~ "Type one in the box"
    for kind <- ~w(today tomorrow starred assigned agents all completed), do: assert(is_binary(Wx.EmptyState.text(kind)), kind)
    assert Wx.EmptyState.text("nope") == nil
    assert Wx.EmptyState.text(nil) == nil
  end
end
