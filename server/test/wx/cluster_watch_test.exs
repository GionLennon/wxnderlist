defmodule Wx.ClusterWatchTest do
  use ExUnit.Case, async: true
  alias Wx.ClusterWatch, as: W

  @a :"wx-production-01ABC@fdaa::1"
  @b :"wx-production-01ABC@fdaa::2"
  @c :"wx-production-01ABC@fdaa::3"
  @new :"wx-production-01XYZ@fdaa::4"

  describe "settle/3" do
    test "the first settle (after a deploy or restart): the speaker says it's deployed" do
      assert W.settle(nil, [@a, @b], true) == {2, {nil, 2}}
      assert W.settle(nil, [@a, @b], false) == {2, nil}
    end

    test "a machine started or stopped: the speaker says so, with before and after" do
      assert W.settle(2, [@a, @b, @c], true) == {3, {2, 3}}
      assert W.settle(3, [@a, @b], true) == {2, {3, 2}}
    end

    test "the others keep count but say nothing" do
      assert W.settle(2, [@a, @b, @c], false) == {3, nil}
    end

    test "nothing changed: nothing said" do
      assert W.settle(2, [@a, @b], true) == {2, nil}
    end

    test "a deploy (machines of two releases) says nothing until it's done" do
      assert W.settle(2, [@a, @new], true) == {2, nil}
      assert W.settle(2, [@a, @b, @new], true) == {3, nil}
      # Once only the new machines are left, the speaker says how many.
      assert W.settle(nil, [@new, :"wx-production-01XYZ@fdaa::5"], true) == {2, {nil, 2}}
      assert W.same_release?([@new, :"wx-production-01XYZ@fdaa::5"])
      refute W.same_release?([@a, @new])
    end
  end

  test "the machine up longest speaks; ties go to the smaller name" do
    assert W.speaker([{@b, 100}, {@a, 200}, {@c, 300}]) == @b
    assert W.speaker([{@b, 100}, {@a, 100}]) == @a
    assert W.speaker([]) == nil
  end

  test "the message: which server, how many now and before, each machine's sockets" do
    assert W.message("wx-production", 2, 3, [15_230, 15_004, 12]) ==
             {"wx-production: 3 machines now (was 2)", "Sockets on each: 15,230 · 15,004 · 12."}

    assert W.message("wx-staging", 2, 1, [nil]) == {"wx-staging: 1 machine now (was 2)", "Sockets on each: ?."}
    # After a deploy: which commit, and how many machines.
    assert W.message("wx-staging", nil, 2, [3, 0], "aa4a6e6") == {"wx-staging: deployed aa4a6e6", "2 machines. Sockets on each: 3 · 0."}
    assert W.message("wx-staging", nil, 1, [3]) == {"wx-staging: deployed", "1 machine. Sockets on each: 3."}
  end

  test "a server's short name" do
    assert W.server_name("wx-staging.fly.dev") == "wx-staging"
    assert W.server_name("lists.example.com") == "lists.example.com"
  end

  test "off unless someone is named" do
    assert W.init(to: nil) == :ignore
    assert W.init(to: "") == :ignore
  end
end
