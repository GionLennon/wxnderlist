// A minimal MCP Apps host for a headless check of server/priv/mcp/app.html,
// using the official AppBridge from @modelcontextprotocol/ext-apps.
import { AppBridge, PostMessageTransport } from "@modelcontextprotocol/ext-apps/app-bridge";

window.log = [];
window.startHost = async ({ html, toolName, args, result, responses, hostCapabilities, width = 520, displayMode = "inline" }) => {
  const iframe = document.createElement("iframe");
  iframe.setAttribute("sandbox", "allow-scripts");
  iframe.style.width = `${width}px`;
  iframe.style.height = "600px";
  iframe.srcdoc = html;
  document.body.append(iframe);
  // Connect immediately so the iframe’s initial handshake cannot race the load event.

  const bridge = new AppBridge(null, { name: "wx-test-host", version: "1.0.0" }, hostCapabilities || { serverTools: {}, openLinks: {}, updateModelContext: { text: {} } }, {
    hostContext: {
      theme: "dark",
      displayMode,
      availableDisplayModes: ["inline", "fullscreen"],
      containerDimensions: { width, maxHeight: 600 },
      timeZone: "UTC",
      locale: "en-US",
      styles: { variables: { "--color-background-primary": "rgb(16, 16, 16)", "--color-text-primary": "rgb(240, 240, 240)" } },
      toolInfo: { tool: { name: toolName, inputSchema: { type: "object" } } },
    },
  });
  bridge.oncalltool = async (params) => {
    log.push(["tools/call", params]);
    const r = responses[params.name];
    return typeof r === "function" ? r(params) : r;
  };
  bridge.onupdatemodelcontext = async (p) => { log.push(["update-model-context", p]); return {}; };
  bridge.onsizechange = (p) => log.push(["size-changed", p]);
  bridge.onrequestdisplaymode = async (p) => { log.push(["request-display-mode", p]); return { mode: p.mode }; };
  bridge.onmessage = async (p) => { log.push(["message", p]); return {}; };
  bridge.onopenlink = async (p) => { log.push(["open-link", p]); return {}; };
  bridge.oninitialized = () => {
    log.push(["initialized", bridge.getAppCapabilities ? bridge.getAppCapabilities() : null]);
    if (!result) return; // a host that opens a view and gives it nothing
    bridge.sendToolInput({ arguments: args });
    bridge.sendToolResult(result);
  };
  await bridge.connect(new PostMessageTransport(iframe.contentWindow, iframe.contentWindow));
  window.bridge = bridge;
};
