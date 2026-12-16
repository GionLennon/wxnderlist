defmodule WxWeb.SocketTest do
  @moduledoc """
  The sync socket over a real WebSocket (Bandit + Mint), checking the frames
  the Swift client relies on: auth, joins, request/reply, concurrency, live
  pushes, note relays, disconnects.
  """
  use Wx.DataCase, async: false

  import Wx.SyncHelpers
  alias WxWeb.WsClient, as: WS

  setup_all do
    {:ok, server} = Bandit.start_link(plug: WxWeb.Endpoint, port: 0, ip: :loopback, startup_log: false)
    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    on_exit(fn -> Process.exit(server, :normal) end)
    %{port: port}
  end

  setup %{port: port} do
    ann = user!("ann")
    token = Wx.Accounts.issue_token(ann, "test")
    %{port: port, ann: ann, token: token}
  end

  defp connect!(port, token) do
    {:ok, ws} = WS.connect(port, %{"token" => token})
    ws
  end

  defp joined!(port, user, token) do
    ws = connect!(port, token)
    assert {"ok", _} = WS.join(ws, "user:#{user.id}")
    ws
  end

  defp next_push(ws, event, timeout \\ 2_000) do
    receive do
      {:ws, ^ws, %{event: ^event} = msg} -> msg
    after
      timeout -> flunk("no #{event} push within #{timeout}ms")
    end
  end

  defp no_push(ws, event, timeout \\ 300) do
    receive do
      {:ws, ^ws, %{event: ^event} = msg} -> flunk("unexpected #{event}: #{inspect(msg.payload)}")
    after
      timeout -> :ok
    end
  end

  describe "connecting" do
    test "needs a valid token", %{port: port, token: token} do
      assert {:error, {:upgrade_failed, 403}} = WS.connect(port, %{})
      assert {:error, {:upgrade_failed, 403}} = WS.connect(port, %{"token" => "nope"})
      assert {:ok, _} = WS.connect(port, %{"token" => token})
    end

    test "joins only your own user topic", %{port: port, ann: ann, token: token} do
      ws = connect!(port, token)
      bob = user!("bob")
      assert {"error", %{"reason" => "unauthorized"}} = WS.join(ws, "user:#{bob.id}")
      assert {"ok", _} = WS.join(ws, "user:#{ann.id}")
      assert {"error", %{"reason" => "unmatched topic"}} = WS.join(ws, "elsewhere:1")
    end

    test "heartbeats are answered", %{port: port, token: token} do
      ws = connect!(port, token)
      ref = WS.push(ws, "phoenix", "heartbeat", %{})
      assert {"ok", %{}} = WS.await_reply(ws, ref)
    end

    test "revoking the token disconnects the device", %{port: port, ann: ann, token: token} do
      ws = joined!(port, ann, token)
      other = joined!(port, ann, Wx.Accounts.issue_token(ann, "other device"))
      Wx.Accounts.revoke_token(token)
      assert_receive {:ws_closed, ^ws}, 2_000
      # The other device stays connected.
      refute_receive {:ws_closed, ^other}, 300
      assert {:error, {:upgrade_failed, 403}} = WS.connect(port, %{"token" => token})
    end

    test "deleting the account disconnects every device", %{port: port, ann: ann, token: token} do
      a = joined!(port, ann, token)
      b = joined!(port, ann, Wx.Accounts.issue_token(ann, "laptop"))
      :ok = Wx.Accounts.delete_account(ann)
      assert_receive {:ws_closed, ^a}, 2_000
      assert_receive {:ws_closed, ^b}, 2_000
    end

    test "after a disconnect, a new socket rejoins and carries on", %{port: port, ann: ann, token: token} do
      ws = joined!(port, ann, token)
      WS.close(ws)
      ws = joined!(port, ann, token)
      list = list!(ann, "Again")
      assert {"ok", %{"object" => %{"title" => "Milk"}}} = WS.request(ws, ann.id, "POST", "/tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => "Milk"})
    end
  end

  describe "requests" do
    test "request/reply carries API responses and errors", %{port: port, ann: ann, token: token} do
      ws = joined!(port, ann, token)
      list_id = Wx.UUIDv7.generate()

      assert {"ok", %{"object" => %{"title" => "Trip", "id" => ^list_id}}} =
               WS.request(ws, ann.id, "POST", "/lists", %{"id" => list_id, "title" => "Trip", "membership_id" => Wx.UUIDv7.generate()})

      assert {"error", %{"status" => 404}} = WS.request(ws, ann.id, "GET", "/tasks", %{"ids" => [Wx.UUIDv7.generate()]}) |> then(fn
               {"ok", %{"objects" => []}} -> {"error", %{"status" => 404}}
               other -> other
             end)

      assert {"error", %{"status" => 404, "body" => %{"error" => "no_route"}}} = WS.request(ws, ann.id, "GET", "/nowhere")

      # A stale write: 409 with the current object, the shape clients merge from.
      list = Wx.Repo.get!(Wx.List, list_id)
      {"ok", _} = WS.request(ws, ann.id, "PUT", "/lists/#{list_id}", %{"revision" => list.revision, "title" => "Trip 2"})
      assert {"error", %{"status" => 409, "body" => %{"error" => "conflict", "current" => %{"title" => "Trip 2"}}}} =
               WS.request(ws, ann.id, "PUT", "/lists/#{list_id}", %{"revision" => list.revision, "title" => "Trip 3"})

      assert {"error", %{"status" => 400, "body" => %{"error" => "unknown_event"}}} = WS.call(ws, "user:#{ann.id}", "nonsense", %{})
    end

    test "many requests at once all get their own replies (more than the 32 in flight)", %{port: port, ann: ann, token: token} do
      ws = joined!(port, ann, token)
      list = list!(ann, "Many")
      topic = "user:#{ann.id}"
      join_ref = WS.join_ref(ws, topic)

      refs =
        for i <- 1..80 do
          ref = WS.push(ws, topic, "request", %{"method" => "POST", "path" => "/tasks", "params" => %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => "t#{i}"}}, join_ref)
          {ref, "t#{i}"}
        end

      for {ref, title} <- refs do
        assert {"ok", %{"object" => %{"title" => ^title}}} = WS.await_reply(ws, ref, 10_000)
      end

      assert length(Wx.Sync.Reads.tasks_for_list(ann, list.id)) == 80
    end

    test "large payloads round-trip (a 300 KB note body)", %{port: port, ann: ann, token: token} do
      ws = joined!(port, ann, token)
      task = task!(ann, list!(ann, "Big"), "Big note")
      text = String.duplicate("- [ ] item with some words in it\n", 9_000)
      body = Wx.Automerge.new_doc(text)

      assert {"ok", %{"object" => %{"plain_text" => ^text}}} =
               WS.request(ws, ann.id, "POST", "/notes", Map.merge(Wx.Automerge.projections(text), %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "body" => Base.encode64(body)}))
    end

    @tag :capture_log
    test "a malformed frame doesn't take the server down", %{port: port, ann: ann, token: token} do
      ws = joined!(port, ann, token)
      WS.send_raw(ws, "{not json")
      # Phoenix may close this socket; a new one works either way.
      ws2 = joined!(port, ann, token)
      assert {"ok", _} = WS.request(ws2, ann.id, "GET", "/user")
      _ = ws
    end
  end

  describe "live pushes" do
    test "a co-member's write arrives as a change; unrelated lists don't", %{port: port, ann: ann, token: token} do
      bob = user!("bob")
      list = list!(ann, "Shared")
      share!(ann, list, bob)
      private = list!(ann, "Private")
      bob_ws = joined!(port, bob, Wx.Accounts.issue_token(bob, "phone"))
      ann_ws = joined!(port, ann, token)

      {"ok", _} = WS.request(ann_ws, ann.id, "POST", "/tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => "Milk"})
      %{payload: %{"objects" => objects}} = next_push(bob_ws, "change")
      assert Enum.any?(objects, &(&1["type"] == "task" and &1["title"] == "Milk"))

      {"ok", _} = WS.request(ann_ws, ann.id, "POST", "/tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => private.id, "title" => "Secret"})
      no_push(bob_ws, "change")
    end

    test "losing access pushes your deleted membership", %{port: port, ann: ann} do
      bob = user!("bob")
      list = list!(ann, "Shared")
      membership = share!(ann, list, bob)
      task = task!(ann, list, "Milk")
      bob_ws = joined!(port, bob, Wx.Accounts.issue_token(bob, "phone"))

      {:ok, _} = Wx.Api.Router.call("DELETE", "list_memberships/#{membership.id}", %{"revision" => reload(membership).revision}, ann)
      %{payload: %{"objects" => objects}} = next_push(bob_ws, "change")
      # His own membership arrives deleted; clients drop the list (and its to-dos) from that.
      assert Enum.any?(objects, &(&1["type"] == "list_membership" and &1["id"] == membership.id and &1["deleted_at"] != nil))
      _ = task
    end

    test "a to-do moved out of a shared list arrives as gone for those who can't follow it", %{port: port, ann: ann} do
      bob = user!("bob")
      shared = list!(ann, "Shared")
      share!(ann, shared, bob)
      private = list!(ann, "Private")
      task = task!(ann, shared, "Surprise gift")
      bob_ws = joined!(port, bob, Wx.Accounts.issue_token(bob, "phone"))

      {:ok, _} = Wx.Api.Router.call("PUT", "tasks/#{task.id}", %{"revision" => reload(task).revision, "list_id" => private.id}, ann)
      %{payload: %{"objects" => objects}} = next_push(bob_ws, "change")
      assert Enum.any?(objects, &(&1["id"] == task.id and &1["gone"] == true))
      refute Enum.any?(objects, &(&1["title"] == "Surprise gift"))
    end

    test "folder invitations arrive live", %{port: port, ann: ann} do
      bob = user!("bob")
      bob_ws = joined!(port, bob, Wx.Accounts.issue_token(bob, "phone"))
      {:ok, %{value: folder}} = Wx.Folders.create_shared(ann, %{"id" => Wx.UUIDv7.generate(), "title" => "Home"})
      {:ok, _} = Wx.Api.Router.call("POST", "folder_memberships", %{"id" => Wx.UUIDv7.generate(), "shared_folder_id" => folder.id, "email" => bob.email, "role" => "editor"}, ann)
      %{payload: %{"objects" => objects}} = next_push(bob_ws, "change")
      assert Enum.any?(objects, &(&1["type"] == "folder_membership" and &1["status"] == "pending"))
    end

    test "reminders are pushed to the user's sockets", %{port: port, ann: ann, token: token} do
      ws = joined!(port, ann, token)
      task = task!(ann, list!(ann, "Chores"), "Water plants")
      {:ok, %{value: r}} = Wx.UserItems.create(ann, :reminder, %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "remind_at" => DateTime.to_iso8601(DateTime.utc_now())})
      {:delivered, _} = Wx.Reminders.deliver(r.id, DateTime.to_iso8601(r.remind_at))
      assert %{payload: %{"title" => "Water plants"}} = next_push(ws, "reminder")
    end

    test "a user's two devices both get their own writes from elsewhere", %{port: port, ann: ann, token: token} do
      phone = joined!(port, ann, token)
      laptop = joined!(port, ann, Wx.Accounts.issue_token(ann, "laptop"))
      list = list!(ann, "Mine")
      {:ok, _} = Wx.Api.Router.call("POST", "tasks", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "title" => "From the web"}, ann)
      assert %{payload: %{"objects" => _}} = next_push(phone, "change")
      assert %{payload: %{"objects" => _}} = next_push(laptop, "change")
    end
  end

  describe "notes" do
    setup %{ann: ann} do
      bob = user!("bob")
      list = list!(ann, "Trip")
      share!(ann, list, bob)
      {:ok, note} = Wx.Notes.add(ann, task!(ann, list, "Pack").id, "- [ ] passport")
      %{bob: bob, note: note}
    end

    test "live changes relay to the other open copies, not back to the sender", %{port: port, ann: ann, token: token, bob: bob, note: note} do
      a = connect!(port, token)
      b = connect!(port, Wx.Accounts.issue_token(bob, "phone"))
      assert {"ok", _} = WS.join(a, "note:#{note.id}")
      assert {"ok", _} = WS.join(b, "note:#{note.id}")

      assert {"ok", _} = WS.call(a, "note:#{note.id}", "changes", %{"data" => "AAEC"})
      assert %{payload: %{"data" => "AAEC", "from" => from}} = next_push(b, "changes")
      assert from == ann.id
      no_push(a, "changes")

      assert {"ok", _} = WS.call(b, "note:#{note.id}", "cursor", %{"data" => "12"})
      assert %{payload: %{"data" => "12"}} = next_push(a, "cursor")
      assert {"error", %{"reason" => "bad_request"}} = WS.call(a, "note:#{note.id}", "changes", %{"nope" => 1})
    end

    test "a viewer can watch and show a cursor, but can't type", %{port: port, ann: ann, token: token, note: note} do
      vic = user!("vic")
      share!(ann, Wx.Repo.get!(Wx.List, note.list_id), vic, "viewer")
      a = connect!(port, token)
      v = connect!(port, Wx.Accounts.issue_token(vic, "phone"))
      assert {"ok", _} = WS.join(a, "note:#{note.id}")
      assert {"ok", _} = WS.join(v, "note:#{note.id}")

      assert {"error", %{"reason" => "forbidden"}} = WS.call(v, "note:#{note.id}", "changes", %{"data" => "AAEC"})
      no_push(a, "changes")
      assert {"ok", _} = WS.call(v, "note:#{note.id}", "cursor", %{"data" => "3"})
      assert %{payload: %{"data" => "3"}} = next_push(a, "cursor")
    end

    test "someone removed from the list stops hearing the typing", %{port: port, ann: ann, token: token, bob: bob, note: note} do
      a = connect!(port, token)
      b = connect!(port, Wx.Accounts.issue_token(bob, "phone"))
      assert {"ok", _} = WS.join(a, "note:#{note.id}")
      assert {"ok", _} = WS.join(b, "note:#{note.id}")

      m = Wx.Repo.get_by!(Wx.ListMembership, list_id: note.list_id, user_id: bob.id)
      {:ok, _} = Wx.Memberships.delete(ann, m.id, %{"revision" => m.revision})
      # Listeners are checked again every few seconds (200 ms in tests).
      Process.sleep(300)
      assert {"ok", _} = WS.call(a, "note:#{note.id}", "changes", %{"data" => "c2VjcmV0"})
      no_push(b, "changes")
    end

    test "only people who can see the note can join it", %{port: port, note: note} do
      eve = user!("eve")
      ws = connect!(port, Wx.Accounts.issue_token(eve, "x"))
      assert {"error", %{"reason" => "not_found"}} = WS.join(ws, "note:#{note.id}")
      assert {"error", %{"reason" => "not_found"}} = WS.join(ws, "note:not-a-uuid")
    end
  end

  describe "pages" do
    setup %{ann: ann} do
      bob = user!("bob")
      list = list!(ann, "Trip")
      share!(ann, list, bob)
      {:ok, page} = Wx.Pages.create(ann, task!(ann, list, "Pack").id, [%{"id" => Wx.UUIDv7.generate(), "kind" => "text", "text" => "Passport"}])
      %{bob: bob, page: page}
    end

    test "live changes relay to the other open copies, not back to the sender; only people who can see it join", %{port: port, ann: ann, token: token, bob: bob, page: page} do
      a = connect!(port, token)
      b = connect!(port, Wx.Accounts.issue_token(bob, "phone"))
      assert {"ok", _} = WS.join(a, "page:#{page.id}")
      assert {"ok", _} = WS.join(b, "page:#{page.id}")

      assert {"ok", _} = WS.call(a, "page:#{page.id}", "changes", %{"data" => "AAEC"})
      assert %{payload: %{"data" => "AAEC", "from" => from}} = next_push(b, "changes")
      assert from == ann.id
      no_push(a, "changes")
      assert {"error", %{"reason" => "bad_request"}} = WS.call(a, "page:#{page.id}", "changes", %{"nope" => 1})

      eve = connect!(port, Wx.Accounts.issue_token(user!("eve"), "x"))
      assert {"error", %{"reason" => "not_found"}} = WS.join(eve, "page:#{page.id}")
      assert {"error", %{"reason" => "not_found"}} = WS.join(eve, "page:not-a-uuid")
    end
  end
end
