defmodule WxWeb.ListChannelTest do
  @moduledoc "Presence on list:<id>: who has the list open, and which item."
  use WxWeb.ChannelCase, async: false

  setup do
    ann = user!("ann")
    bob = user!("bob")
    eve = user!("eve")
    list = list!(ann, "Groceries")
    share!(ann, list, bob)
    {:ok, ann: ann, bob: bob, eve: eve, list: reload(list), milk: task!(ann, list, "Milk")}
  end

  defp join_list(user, list) do
    {:ok, socket} = connect(WxWeb.UserSocket, %{"token" => Wx.Accounts.issue_token(user)})
    subscribe_and_join(socket, "list:#{list.id}", %{})
  end

  # Presence is eventually consistent and both sockets' pushes arrive here:
  # wait for a push that shows what's expected.
  defp await_people(check, tries \\ 10) do
    assert_push "presence", %{people: people}

    cond do
      check.(people) -> people
      tries > 0 -> await_people(check, tries - 1)
      true -> flunk("presence never showed what was expected: #{inspect(people)}")
    end
  end

  test "joining shows who's here; opening an item tells everyone", c do
    {:ok, _, ann} = join_list(c.ann, c.list)
    await_people(&(Enum.map(&1, fn p -> p.user_id end) == [c.ann.id]))

    {:ok, _, _bob} = join_list(c.bob, c.list)
    await_people(&(Enum.sort(Enum.map(&1, fn p -> p.user_id end)) == Enum.sort([c.ann.id, c.bob.id])))

    ref = push(ann, "open", %{"task_id" => c.milk.id})
    assert_reply ref, :ok
    await_people(&(Enum.find(&1, fn p -> p.user_id == c.ann.id end).open == c.milk.id))

    ref = push(ann, "open", %{"task_id" => "not an id"})
    assert_reply ref, :ok
    await_people(&(Enum.find(&1, fn p -> p.user_id == c.ann.id end).open == nil))
  end

  test "idle: a person is idle only when every copy of theirs is, and opening keeps it", c do
    {:ok, _, ann} = join_list(c.ann, c.list)
    {:ok, _, ann2} = join_list(c.ann, c.list)
    ann_now = fn people -> Enum.find(people, &(&1.user_id == c.ann.id)) end
    await_people(&(ann_now.(&1) && ann_now.(&1).idle == false))

    ref = push(ann, "idle", %{"idle" => true})
    assert_reply ref, :ok
    # The other copy is still active: not idle yet.
    await_people(&(ann_now.(&1).idle == false))

    ref = push(ann2, "idle", %{"idle" => true})
    assert_reply ref, :ok
    await_people(&(ann_now.(&1).idle == true))

    # Opening an item doesn't wake it up by itself; saying so does.
    ref = push(ann2, "open", %{"task_id" => c.milk.id})
    assert_reply ref, :ok
    await_people(&(ann_now.(&1).open == c.milk.id and ann_now.(&1).idle == true))
    ref = push(ann2, "idle", %{"idle" => false})
    assert_reply ref, :ok
    await_people(&(ann_now.(&1).idle == false))

    ref = push(ann, "idle", %{"idle" => "yes"})
    assert_reply ref, :error, %{reason: "bad_request"}
  end

  test "only people who can read the list can join", c do
    assert {:error, %{reason: "not_found"}} = join_list(c.eve, c.list)
    assert {:error, %{reason: "not_found"}} = join_list(c.ann, %{id: "nope"})
  end

  test "someone removed from the list stops hearing who's here, and isn't here any more", c do
    {:ok, _, ann} = join_list(c.ann, c.list)
    {:ok, _, bob} = join_list(c.bob, c.list)
    await_people(&(length(&1) == 2))
    Process.unlink(bob.channel_pid)
    gone = Process.monitor(bob.channel_pid)

    membership = Wx.Repo.get_by!(Wx.ListMembership, list_id: c.list.id, user_id: c.bob.id)
    {:ok, _} = Wx.Api.Router.call("DELETE", "list_memberships/#{membership.id}", %{"revision" => membership.revision}, c.ann)
    # Longer than a check is trusted for (config/test.exs).
    Process.sleep(250)
    ref = push(ann, "open", %{"task_id" => c.milk.id})
    assert_reply ref, :ok

    assert_receive {:DOWN, ^gone, _, _, _}, 1_000
    await_people(&(Enum.map(&1, fn p -> p.user_id end) == [c.ann.id]))
  end

  test "their agent goes with them: its sockets stop hearing the list, and can't write or join again", c do
    {:ok, agent} = Wx.Agents.create_identity(c.bob, "Helper", nil)
    {:ok, _} = Wx.Api.Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => c.list.id, "agent_id" => agent.id}, c.bob)
    {:ok, _, ann} = join_list(c.ann, c.list)
    {:ok, _, helper} = join_list(agent, c.list)
    await_people(&(length(&1) == 2))
    {:ok, _, requests} = helper |> then(fn _ -> connect(WxWeb.UserSocket, %{"token" => Wx.Accounts.issue_token(agent)}) end) |> elem(1) |> subscribe_and_join("user:#{agent.id}", %{})
    Process.unlink(helper.channel_pid)
    gone = Process.monitor(helper.channel_pid)

    membership = Wx.Repo.get_by!(Wx.ListMembership, list_id: c.list.id, user_id: c.bob.id)
    {:ok, _} = Wx.Api.Router.call("DELETE", "list_memberships/#{membership.id}", %{"revision" => membership.revision}, c.ann)

    ref = push(requests, "request", %{"method" => "GET", "path" => "/tasks", "params" => %{"list_id" => c.list.id}})
    assert_reply ref, :ok, %{objects: []}
    ref = push(requests, "request", %{"method" => "POST", "path" => "/tasks", "params" => %{"id" => Wx.UUIDv7.generate(), "list_id" => c.list.id, "title" => "Still here"}})
    assert_reply ref, :error, %{status: 404}

    Process.sleep(250)
    ref = push(ann, "open", %{"task_id" => c.milk.id})
    assert_reply ref, :ok
    assert_receive {:DOWN, ^gone, _, _, _}, 1_000
    assert {:error, %{reason: "not_found"}} = join_list(agent, c.list)
  end
end
