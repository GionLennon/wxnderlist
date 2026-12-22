defmodule WxWeb.MCPSettingsTest do
  # Your own settings over remote MCP (Wx.MCP.Settings): only As me, reading with Read, changing with Write.
  use WxWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import Wx.SyncHelpers
  alias Wx.Repo

  # An OAuth connection: acting as `actor` (the owner, or one of the owner's agents) with these scopes.
  defp oauth_token(owner, actor, scopes) do
    token = Wx.MCP.Client.random()

    %Wx.MCP.Grant{
      id: Wx.UUIDv7.generate(), owner_id: owner.id, actor_id: actor.id, client_id: "https://claude.ai", client_name: "Claude",
      scopes: scopes, resource: Wx.MCP.OAuth.resource(), redirect_uri: "https://claude.ai/cb", challenge: "x",
      pending: %{}, created_at: DateTime.utc_now(), access_until: DateTime.add(DateTime.utc_now(), 3600),
      access_hash: Wx.MCP.Client.hash(token)
    }
    |> Repo.insert!()

    token
  end

  defp rpc(token, method, params) do
    build_conn()
    |> put_req_header("authorization", "Bearer #{token}")
    |> put_req_header("content-type", "application/json")
    |> post("/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: method, params: params}))
  end

  defp names(token), do: token |> rpc("tools/list", %{}) |> json_response(200) |> get_in(["result", "tools"]) |> Enum.map(& &1["name"])

  defp tool(token, name, args) do
    %{"result" => %{"content" => [%{"text" => text}], "isError" => error?}} = token |> rpc("tools/call", %{name: name, arguments: args}) |> json_response(200)
    {error?, if(error?, do: text, else: Jason.decode!(text))}
  end

  defp stored(user), do: Repo.all(from s in Wx.Setting, where: s.user_id == ^user.id and is_nil(s.deleted_at), select: {s.key, s.value}) |> Map.new()

  setup do
    ann = user!("ann")
    %{ann: ann, rw: oauth_token(ann, ann, ~w(wx:read wx:write offline_access)), ro: oauth_token(ann, ann, ~w(wx:read offline_access))}
  end

  test "offered to a person's connection: settings with Read, update_settings only with Write", %{rw: rw, ro: ro} do
    assert "settings" in names(rw) and "update_settings" in names(rw)
    assert "settings" in names(ro)
    refute "update_settings" in names(ro)

    # Without Write, a call is refused before it runs (403, asking for Write), like any write.
    resp = rpc(ro, "tools/call", %{name: "update_settings", arguments: %{"sounds" => false}})
    assert resp.status == 403 and json_response(resp, 403)["scope"] =~ "wx:write"
  end

  test "an agent's connection never sees them, and can't call them", %{ann: ann} do
    {:ok, %{agent: agent}} = Wx.Agents.create(ann, "Claude")
    token = oauth_token(ann, agent, ~w(wx:read wx:write wx:share offline_access))
    refute "settings" in names(token) or "update_settings" in names(token)

    assert {true, message} = tool(token, "settings", %{})
    assert message =~ "acting as a person"
    assert {true, _} = tool(token, "update_settings", %{"theme" => "Mint"})
    assert stored(agent) == %{} and stored(ann) == %{}
    # A device token signed in as the agent (wx login --agent) is the same.
    assert {:error, _} = Wx.MCP.call("update_settings", %{"sounds" => false}, agent)
  end

  test "settings: the current values, defaults for what was never changed", %{ann: ann, ro: ro} do
    {:ok, _} = Wx.Api.Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => "theme", "value" => "Mint"}, ann)
    {:ok, _} = Wx.Api.Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => "sounds", "value" => "false"}, ann)
    {:ok, _} = Wx.Api.Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => "time_zone", "value" => "Europe/Berlin"}, ann)

    assert {false, %{"settings" => s}} = tool(ro, "settings", %{})
    assert s["theme"] == "Mint" and s["sounds"] == false and s["time_zone"] == "Europe/Berlin"
    assert s["appearance"] == "system" and s["font"] == "theme" and s["smart_list.today"] == "show" and s["smart_list.all"] == "hide"
    assert s["smart_list.starred"] == "auto" and s["email_notifications"] == true and s["badge"] == "off" and s["start_week"] == "monday"
    # Internal and retired ones aren't settings people choose.
    refute Map.has_key?(s, "activity_read_at") or Map.has_key?(s, "background_photo") or Map.has_key?(s, "detail_style") or Map.has_key?(s, "background")
    assert Map.keys(s) |> Enum.sort() == Enum.sort(["time_zone" | Wx.MCP.Settings.keys()])

    # An older theme shows as the theme it became, and stays dark if it was.
    user = user!("bob")
    {:ok, _} = Wx.Api.Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => "theme", "value" => "Dark Notes"}, user)
    assert %{"theme" => "Notes", "appearance" => "dark", "time_zone" => nil} = Wx.MCP.Settings.current(user)
  end

  test "update_settings: changes them, all or none, and the person's devices hear about it", %{ann: ann, rw: rw} do
    Phoenix.PubSub.subscribe(Wx.PubSub, Wx.Api.Broadcast.topic(ann.id))
    revision = reload(ann).revision

    assert {false, %{"updated" => updated, "settings" => s}} =
             tool(rw, "update_settings", %{"appearance" => "dark", "smart_list.completed" => "show", "notify_comments" => false, "start_week" => "sunday"})

    assert updated == ~w(appearance notify_comments smart_list.completed start_week)
    assert s["appearance"] == "dark" and s["smart_list.completed"] == "show" and s["notify_comments"] == false and s["start_week"] == "sunday"
    assert %{"appearance" => "dark", "smart_list.completed" => "show", "notify_comments" => "false", "start_week" => "sunday"} = stored(ann)

    # The other devices: a live update with the rows, and the user's revision moved for a walk.
    assert_receive {:wx_change, %{objects: objects}}
    assert objects |> Enum.map(& &1.key) |> Enum.sort() == updated
    assert reload(ann).revision > revision

    # Changing one again updates its row (from its revision); the same value writes nothing.
    assert {false, %{"updated" => ["appearance"]}} = tool(rw, "update_settings", %{"appearance" => "light", "start_week" => "sunday"})
    assert {false, %{"updated" => []}} = tool(rw, "update_settings", %{"appearance" => "light"})
    assert stored(ann)["appearance"] == "light"
    assert Repo.aggregate(from(s in Wx.Setting, where: s.user_id == ^ann.id and s.key == "appearance"), :count) == 1

    # A bad value or an unknown setting changes nothing, and says what's allowed.
    assert {true, message} = tool(rw, "update_settings", %{"appearance" => "light", "smart_list.today" => "sometimes"})
    assert message =~ "smart_list.today is one of: show, auto, hide"
    assert {true, message} = tool(rw, "update_settings", %{"sounds" => "loud"})
    assert message =~ "sounds is true or false"
    assert {true, message} = tool(rw, "update_settings", %{"email" => "x@example.com"})
    assert message =~ "isn't a setting" and message =~ "theme"
    assert {true, message} = tool(rw, "update_settings", %{"time_zone" => "Europe/Paris"})
    assert message =~ "time_zone"
    assert {true, _} = tool(rw, "update_settings", %{"activity_read_at" => ""})
    assert {true, _} = tool(rw, "update_settings", %{})
    # Older themes are accepted from older apps, not chosen here.
    assert {true, message} = tool(rw, "update_settings", %{"theme" => "Dracula"})
    assert message =~ "Mint"
    assert stored(ann)["smart_list.today"] == nil and stored(ann)["appearance"] == "light"
  end

  test "choosing a theme keeps the font on screen, as in the apps, unless a font is given", %{ann: ann, rw: rw} do
    # Classic's font is rounded; the font follows the theme until someone picks one.
    assert {false, %{"updated" => ["font", "theme"]}} = tool(rw, "update_settings", %{"theme" => "Notes"})
    assert %{"theme" => "Notes", "font" => "rounded"} = stored(ann)

    assert {false, %{"updated" => ["font", "theme"]}} = tool(rw, "update_settings", %{"theme" => "Mint", "font" => "serif"})
    assert %{"theme" => "Mint", "font" => "serif"} = stored(ann)

    assert {false, %{"updated" => []}} = tool(rw, "update_settings", %{"theme" => "Mint"})
  end

  test "a person's own device token (wx login) gets both", %{ann: ann} do
    token = Wx.Accounts.issue_token(ann, "cli")
    assert "settings" in names(token) and "update_settings" in names(token)
    assert {false, %{"updated" => ["badge"]}} = tool(token, "update_settings", %{"badge" => "inbox"})
  end

  test "the tool descriptions say what each setting means and its values", %{rw: rw} do
    tools = rw |> rpc("tools/list", %{}) |> json_response(200) |> get_in(["result", "tools"]) |> Map.new(&{&1["name"], &1})
    read = tools["settings"]
    write = tools["update_settings"]
    assert read["annotations"]["readOnlyHint"] == true and write["annotations"]["readOnlyHint"] == false

    for key <- Wx.MCP.Settings.keys() do
      assert read["description"] =~ key
      prop = write["inputSchema"]["properties"][key]
      assert is_binary(prop["description"]) and prop["description"] != "", key
      assert prop["type"] == "boolean" or prop["enum"] == Wx.MCP.Settings.values(key), key
    end

    assert write["inputSchema"]["properties"]["theme"]["enum"] == Wx.Theme.names()
    refute Map.has_key?(write["inputSchema"]["properties"], "time_zone")
  end

  test "remove_picture: back to the initials, only as me with Write", %{ann: ann, rw: rw, ro: ro} do
    ann |> Ecto.Changeset.change(avatar_key: "avatars/#{ann.id}/1") |> Repo.update!()
    refute "remove_picture" in names(ro)
    assert rpc(ro, "tools/call", %{name: "remove_picture", arguments: %{}}).status == 403
    assert Repo.get!(Wx.User, ann.id).avatar_key

    assert {false, %{"removed" => true}} = tool(rw, "remove_picture", %{})
    assert Repo.get!(Wx.User, ann.id).avatar_key == nil
    assert {false, %{"removed" => false}} = tool(rw, "remove_picture", %{})
  end
end
