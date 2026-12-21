defmodule WxWeb.MCPAppsTest do
  @moduledoc "MCP Apps over remote MCP (Wx.MCP.Apps, docs/mcp-apps.md)."
  use WxWeb.ConnCase, async: true

  import Wx.SyncHelpers

  @ext "io.modelcontextprotocol/ui"
  @mime "text/html;profile=mcp-app"
  @uri "ui://wxnderlist/app.html"
  @home "ui://wxnderlist/home.html"
  @apps %{"extensions" => %{@ext => %{"mimeTypes" => [@mime]}}}

  setup do
    ann = user!("ann")
    %{ann: ann, token: Wx.Accounts.issue_token(ann, "agent")}
  end

  defp post_rpc(token, body, session \\ nil) do
    conn = build_conn() |> put_req_header("authorization", "Bearer #{token}") |> put_req_header("content-type", "application/json")
    conn = if session, do: put_req_header(conn, "mcp-session-id", session), else: conn
    post(conn, "/mcp", Jason.encode!(body))
  end

  defp rpc(token, method, params \\ %{}, session \\ nil), do: post_rpc(token, %{jsonrpc: "2.0", id: 1, method: method, params: params}, session)

  defp initialize(token, capabilities) do
    conn = rpc(token, "initialize", %{protocolVersion: "2025-06-18", capabilities: capabilities, clientInfo: %{name: "test", version: "1"}})
    {json_response(conn, 200)["result"], conn |> get_resp_header("mcp-session-id") |> List.first()}
  end

  defp tools(token, session, params \\ %{}), do: rpc(token, "tools/list", params, session) |> json_response(200) |> get_in(["result", "tools"]) |> Map.new(&{&1["name"], &1})

  test "a client that says it doesn't draw MCP Apps sees no UI at all", %{token: token} do
    for caps <- [%{}, %{"extensions" => %{}}, %{"extensions" => %{@ext => %{"mimeTypes" => ["text/x-something-else"]}}}] do
      {result, session} = initialize(token, caps)
      assert result["capabilities"] == %{"tools" => %{}}
      assert "wxno." <> _ = session

      assert Enum.all?(Map.values(tools(token, session)), &(not Map.has_key?(&1, "_meta")))
      refute Map.has_key?(tools(token, session), "open"), "open is nothing without its view"
      assert %{"result" => %{"resources" => []}} = rpc(token, "resources/list", %{}, session) |> json_response(200)
    end
  end

  test "a client that sends back no session id gets the views, as every client did before negotiation", %{token: token} do
    assert %{"ui" => %{"resourceUri" => @uri}} = tools(token, nil)["task"]["_meta"]
    assert %{"result" => %{"resources" => [%{"uri" => @uri}, %{"uri" => @home}]}} = rpc(token, "resources/list") |> json_response(200)
  end

  test "a client that draws them gets a session id, the extension, and views linked to task, tasks and inbox", %{token: token} do
    {result, session} = initialize(token, @apps)
    assert "wxui." <> _ = session
    assert %{"tools" => %{}, "resources" => %{}, "extensions" => %{@ext => %{}}} = result["capabilities"]

    tools = tools(token, session)
    for name <- ~w(task tasks) do
      assert %{"ui" => %{"resourceUri" => @uri}, "ui/resourceUri" => @uri} = tools[name]["_meta"]
    end

    refute Map.has_key?(tools["update_task"], "_meta")
    refute Map.has_key?(tools["comment"], "_meta")


    assert %{"result" => %{"resources" => [%{"uri" => @uri, "mimeType" => @mime, "name" => _}, %{"uri" => @home, "mimeType" => @mime}]}} = rpc(token, "resources/list", %{}, session) |> json_response(200)

    assert %{"result" => %{"contents" => [%{"uri" => @uri, "mimeType" => @mime, "text" => html, "_meta" => %{"ui" => %{"prefersBorder" => true}}}]}} =
             rpc(token, "resources/read", %{uri: @uri}, session) |> json_response(200)

    assert html =~ "<!doctype html>"
    assert %{"error" => %{"code" => -32002}} = rpc(token, "resources/read", %{uri: "ui://wxnderlist/nope.html"}, session) |> json_response(200)
  end

  test "a person can open it beside a conversation, it isn't in the assistant's sidebar, and its page opens beside the chat", %{token: token} do
    {_, session} = initialize(token, @apps)
    open = tools(token, session)["open"]

    assert %{"ui" => %{"resourceUri" => @home} = ui, "openai/ui" => %{"entrypoints" => [%{"type" => "thread"}]}} = open["_meta"]
    refute Map.has_key?(ui, "visibility")
    assert open["title"] == "Wxnderlist"
    assert [%{"src" => src, "mimeType" => "image/png", "sizes" => ["192x192"]}] = open["icons"]
    assert build_conn() |> get(URI.parse(src).path) |> response(200) =~ "PNG"
    assert open["inputSchema"]["required"] == []
    assert open["annotations"]["readOnlyHint"]

    read = fn uri -> rpc(token, "resources/read", %{uri: uri}, session) |> json_response(200) |> get_in(["result", "contents"]) |> hd() end
    assert %{"mimeType" => @mime, "text" => html, "_meta" => %{"ui" => %{"preferredDisplayMode" => "fullscreen"}, "openai/ui" => %{"availableDisplayModes" => ["inline", "fullscreen"], "preferredDisplayMode" => "fullscreen"}}} = read.(@home)
    assert html =~ ~s(<html data-home="true">)
    # A list shown in a chat stays in the chat.
    assert read.(@uri)["_meta"] == %{"ui" => %{"prefersBorder" => true}}
    assert Wx.MCP.Apps.page([read_only: true], true) =~ ~s(<html data-read-only="true" data-home="true">)
  end

  test "open: Today first, every list in the person's order, and any of them by its id", %{ann: ann, token: token} do
    list = list!(ann, "Groceries")
    task = task!(ann, list, "Oat milk")
    done = task!(ann, list, "Bread")
    {:ok, _} = Wx.Web.update(ann, Wx.Task, "tasks", done.id, %{"completed" => true})
    secret = list!(user!("bob"), "Bob's own")
    {_, session} = initialize(token, @apps)
    call = fn args -> rpc(token, "tools/call", %{name: "open", arguments: args}, session) |> json_response(200) |> Map.fetch!("result") end

    result = call.(%{})
    assert %{"home" => %{"open" => "today", "smart_lists" => smart, "lists" => lists, "at" => at}, "results" => []} = result["structuredContent"]
    assert Enum.map(smart, & &1["name"]) == ~w(today tomorrow starred assigned)
    assert Enum.map(lists, &{&1["title"], &1["open"]}) == [{"Inbox", 0}, {"Groceries", 1}]
    assert {:ok, _, 0} = DateTime.from_iso8601(at)
    assert {:ok, _} = Date.from_iso8601(result["structuredContent"]["home"]["today"])
    assert result["_meta"]["wxTheme"]["light"]["bg"]

    assert %{"home" => %{"open" => id}, "results" => [%{"title" => "Oat milk", "id" => task_id}]} = call.(%{list: list.id})["structuredContent"]
    assert {id, task_id} == {list.id, task.id}
    assert %{"isError" => true} = call.(%{list: secret.id})
  end

  test "a client may name the extension without settings, and a batch with initialize gets the session id too", %{token: token} do
    {_, session} = initialize(token, %{"extensions" => %{@ext => %{}}})
    assert "wxui." <> _ = session

    conn = post_rpc(token, [%{jsonrpc: "2.0", id: 1, method: "initialize", params: %{capabilities: @apps}}, %{jsonrpc: "2.0", method: "notifications/initialized"}])
    assert ["wxui." <> _] = get_resp_header(conn, "mcp-session-id")
  end

  test "per-request capabilities (MCP 2026-07-28) link the views without a session", %{token: token} do
    params = %{"_meta" => %{"io.modelcontextprotocol/clientCapabilities" => @apps}}
    assert tools(token, nil, params)["tasks"]["_meta"]["ui"]["resourceUri"] == @uri
  end

  test "the page is self-contained and speaks the extension", %{token: token} do
    html = Wx.MCP.Apps.html()

    # No outside fetches: no URLs, no external scripts, styles, fonts or images, no network APIs.
    refute html =~ ~r"(https?:)?//[a-z0-9.-]+\.[a-z]{2,}"i
    refute html =~ ~r"\b(src|href)\s*="i
    refute html =~ ~r{@import|url\(}i
    refute html =~ ~r{\b(fetch|XMLHttpRequest|WebSocket|EventSource|sendBeacon)\b}
    # Never draws people's text as HTML.
    refute html =~ ~r{innerHTML|outerHTML|insertAdjacentHTML|document\.write}

    for method <- ~w(ui/initialize ui/notifications/initialized ui/notifications/tool-result ui/notifications/tool-input ui/notifications/host-context-changed
                     ui/notifications/size-changed tools/call ui/open-link ui/request-display-mode ui/update-model-context) do
      assert html =~ method, "the page doesn't use #{method}"
    end

    # The views don't offer to send a prompt on the user's behalf.
    refute html =~ "ui/message"
    refute html =~ "Work on this"

    # It writes only with these tools, and uses the host's theme.
    for tool <- ~w(update_task update_subtask task), do: assert(html =~ ~s("#{tool}"))
    refute html =~ ~s(callTool("check"), "notes are read only: there is no check tool"
    assert html =~ "--color-background-primary" and html =~ "--font-sans"

    # It's what resources/read serves.
    {_, session} = initialize(token, @apps)
    assert %{"result" => %{"contents" => [%{"text" => ^html}]}} = rpc(token, "resources/read", %{uri: @uri}, session) |> json_response(200)
  end

  test "what the list view draws and writes: the tasks result, and update_task", %{ann: ann, token: token} do
    list = list!(ann, "Groceries")
    task = task!(ann, list, "Oat milk")
    {_, session} = initialize(token, @apps)

    call = fn name, args -> rpc(token, "tools/call", %{name: name, arguments: args}, session) |> json_response(200) |> Map.fetch!("result") end

    assert %{"isError" => false, "structuredContent" => %{"results" => [%{"id" => id, "title" => "Oat milk", "completed" => false, "list" => "Groceries"}]}} =
             call.("tasks", %{list: "Groceries"})

    assert id == task.id
    assert %{"isError" => false, "structuredContent" => %{"updated" => %{"completed" => true}}} = call.("update_task", %{task: task.id, completed: true})
    assert reload(task).completed
  end

  test "the view is in the person's own theme, and an agent's is in its person's", %{ann: ann, token: token} do
    {_, session} = initialize(token, @apps)

    theme = fn token, session ->
      rpc(token, "tools/call", %{name: "tasks", arguments: %{list: "today"}}, session) |> json_response(200) |> get_in(["result", "_meta", "wxTheme"])
    end

    colours = fn name, mode -> name |> Wx.Theme.set(mode) |> Wx.ColorSystem.resolve() end

    # Never chose one: Classic, following the chat.
    assert %{"light" => %{"scheme" => "light", "bg" => light}, "dark" => %{"scheme" => "dark", "bg" => dark}} = theme.(token, session)
    assert {light, dark} == {colours.("Classic", "light")["bg.base"], colours.("Classic", "dark")["bg.base"]}

    set = fn key, value -> {:ok, _} = Wx.Api.Router.call("POST", "settings", %{"id" => Wx.UUIDv7.generate(), "key" => key, "value" => value}, ann) end
    set.("theme", "Mint")
    set.("font", "serif")
    mint = colours.("Mint", "dark")
    assert %{"light" => %{"scheme" => "light"}, "dark" => drawn} = theme.(token, session)

    assert drawn == %{
             "scheme" => "dark", "font" => Wx.Theme.fonts()["serif"], "bg" => mint["bg.base"], "bg2" => mint["bg.raised"], "ink" => mint["fg.primary"],
             "ink2" => mint["fg.secondary"], "line" => mint["border.base"], "accent" => mint["solid.base"], "onAccent" => mint["on.solid"],
             "link" => mint["link"], "star" => mint["ribbon"], "danger" => mint["fg.danger"]
           }

    # Always dark: in a light chat too.
    set.("appearance", "dark")
    assert %{"light" => ^drawn, "dark" => ^drawn} = theme.(token, session)

    {:ok, %{token: agent}} = Wx.Agents.create(ann, "Helper")
    {_, session} = initialize(agent, @apps)
    assert %{"light" => ^drawn} = theme.(agent, session)
  end

  test "there's no session to end: DELETE is 405", %{token: token} do
    assert build_conn() |> put_req_header("authorization", "Bearer #{token}") |> delete("/mcp") |> response(405)
  end
end
