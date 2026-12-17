defmodule Wx.MCPEditingTest do
  # The in-memory upload adapter is shared by the test processes.
  use Wx.DataCase, async: false
  import Wx.SyncHelpers
  alias Wx.MCP

  test "every offered tool has an explicit scope, including tools with conditional access" do
    scopes = fn name, args ->
      Wx.MCP.Scopes.required(%{
        "method" => "tools/call",
        "params" => %{"name" => name, "arguments" => args}
      })
    end

    for tool <- MCP.tools() ++ Wx.MCP.Settings.tools(true) do
      assert scopes.(tool.name, %{}) in [["wx:read"], ["wx:write"], ["wx:share"]]
      assert tool.annotations.readOnlyHint == (scopes.(tool.name, %{}) == ["wx:read"]), tool.name
    end

    assert "wx:share" in scopes.("create_list", %{"for" => "Bob"})
    assert "wx:share" in scopes.("update_list", %{"folder" => "other"})
  end

  test "every tool, called with nothing, answers as itself: never \"Unknown tool\"" do
    user = user!("Ann")

    for name <- MCP.tool_names() do
      result = MCP.call(name, %{}, user)
      refute match?({:error, "Unknown tool" <> _}, result), "#{name}: #{inspect(result)}"
    end

    assert MCP.call("no_such_tool", %{}, user) == {:error, "Unknown tool no_such_tool"}
  end

  test "order, reminders, own comments, files and links" do
    user = user!("Ann")
    list = list!(user)
    t = task!(user, list)
    second = task!(user, list, "second")
    args = %{"task" => t.id, "after" => second.id, "reminder" => "2030-09-10T10:00:00Z"}

    assert {:ok, %{updated: %{reminder: "2030-09-10T10:00:00" <> _}}} =
             MCP.call("update_task", args, user)

    assert reload(t).position > second.position

    assert {:ok, %{updated: %{reminder: nil}}} =
             MCP.call("update_task", %{"task" => t.id, "reminder" => "none"}, user)

    assert {:ok, %{added_comment: cid}} =
             MCP.call("comment", %{"task" => t.id, "text" => "Hello"}, user)

    assert {:ok, _} = MCP.call("update_comment", %{"comment" => cid, "text" => "Bye"}, user)
    assert Wx.Repo.get!(Wx.Comment, cid).text == "Bye"
    assert {:error, _} = MCP.call("delete_comment", %{"comment" => cid}, user!("Bob"))
    assert {:ok, _} = MCP.call("delete_comment", %{"comment" => cid}, user)

    assert {:ok, %{added_link: link}} =
             MCP.call("add_link", %{"task" => t.id, "url" => "https://example.org"}, user)

    assert {:ok, _} = MCP.call("delete_link", %{"link" => link}, user)

    assert {:ok, %{file: file}} =
             MCP.call(
               "attach_file",
               %{
                 "task" => t.id,
                 "name" => "a.txt",
                 "content_type" => "text/plain",
                 "data" => Base.encode64("abc")
               },
               user
             )

    assert {:content, _, [%{text: "abc"}]} = MCP.call("file", %{"file" => file}, user)
    assert {:ok, _} = MCP.call("delete_file", %{"file" => file}, user)

    assert {:ok, %{file: f, upload_url: _}} =
             MCP.call(
               "attach_file",
               %{"task" => t.id, "name" => "b", "byte_size" => 5_000_000},
               user
             )

    assert {:error, _} = MCP.call("attach_file", %{"file" => f}, user)
    Wx.Storage.Memory.put("files/" <> f, "test")
    assert {:ok, %{state: "ready"}} = MCP.call("attach_file", %{"file" => f}, user)
  end

  test "folder placement, membership lifecycle and list ownership" do
    u = user!("Ann")
    v = user!("Bob")
    list = list!(u)
    assert {:ok, %{folder: id}} = MCP.call("create_folder", %{"title" => "Personal"}, u)

    move = %{
      "method" => "tools/call",
      "params" => %{"name" => "update_list", "arguments" => %{"folder" => id}}
    }

    assert Wx.MCP.Scopes.required(move, u) == ["wx:write"]
    assert "wx:share" in Wx.MCP.Scopes.required(move, v)

    assert {:ok, _} =
             MCP.call("update_list", %{"list" => list.id, "folder" => id, "title" => "New"}, u)

    assert reload(list).title == "New"
    assert membership!(u, list).private_folder_id == id

    assert {:ok, %{membership: m}} =
             MCP.call("invite", %{"list" => list.id, "email" => v.email}, u)

    assert {:ok, _} = MCP.call("accept_invitation", %{"invitation" => m}, v)
    target = %{"list" => list.id, "user" => v.id, "role" => "viewer"}
    assert {:ok, _} = MCP.call("set_role", target, u)
    assert membership!(v, list).role == "viewer"
    assert {:error, _} = MCP.call("delete_list", %{"list" => list.id}, v)
    assert {:ok, _} = MCP.call("remove_member", target, u)

    assert {:ok, %{folder: shared}} =
             MCP.call("create_folder", %{"title" => "Work", "shared" => true}, u)

    assert {:ok, _} = MCP.call("update_list", %{"list" => list.id, "folder" => shared}, u)
    assert reload(list).shared_folder_id == shared
    assert {:ok, _} = MCP.call("delete_list", %{"list" => list.id}, u)
  end

  test "a claim with no comment or link is working until handed back" do
    u = user!("Ann")
    {:ok, a} = Wx.Agents.create_identity(u, "Bot", nil)
    list = list!(u)
    task = task!(u, list)
    {:ok, _} = Wx.Api.Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => a.id}, u)
    {:ok, _} = Wx.Web.update(u, Wx.Task, "tasks", task.id, %{"assignee_id" => a.id})
    [item] = Wx.AgentWork.waiting(a)
    {:ok, _} = MCP.call("claim", %{"task" => task.id, "trigger" => item.trigger}, a)
    assert {:ok, %{agent_status: "working"}} = MCP.call("task", %{"task" => task.id}, u)

    assert {:ok, %{updated: %{agent_status: nil}}} =
             MCP.call("update_task", %{"task" => task.id, "assignee" => u.id}, a)
  end

  test "\"me\" assigns whoever is signed in, if they're on the list" do
    u = user!("Ann")
    {:ok, a} = Wx.Agents.create_identity(u, "Bot", nil)
    list = list!(u)
    task = task!(u, list)

    assert {:ok, _} = MCP.call("update_task", %{"task" => task.id, "assignee" => "me"}, u)
    assert reload(task).assignee_id == u.id

    {:ok, _} = Wx.Api.Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => list.id, "agent_id" => a.id}, u)
    {:ok, _} = Wx.Web.update(u, Wx.Task, "tasks", task.id, %{"assignee_id" => a.id})
    assert {:ok, _} = MCP.call("update_task", %{"task" => task.id, "assignee" => "@Me"}, a)
    assert reload(task).assignee_id == a.id

    stranger = user!("Zed")
    assert {:error, _} = MCP.call("update_task", %{"task" => task.id, "assignee" => "me"}, stranger)
  end
end
