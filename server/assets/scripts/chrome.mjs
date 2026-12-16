// Headless Chrome for checks and screenshots (shot.mjs, phone-check.mjs): one page, its own
// empty profile, gone when `close` is called.
import {spawn} from "node:child_process"
import {mkdtempSync, readFileSync, writeFileSync} from "node:fs"
import {tmpdir} from "node:os"
import {join} from "node:path"

export const sleep = ms => new Promise(r => setTimeout(r, ms))

export async function open({width = 1400, height = 850, scale = 1, touch = false, dark = false} = {}) {
  const chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  const profile = mkdtempSync(join(tmpdir(), "wx-shot-"))
  const proc = spawn(chrome, ["--headless=new", "--disable-gpu", "--hide-scrollbars", "--remote-debugging-port=0", `--user-data-dir=${profile}`, `--window-size=${width},${height}`, "about:blank"], {stdio: "ignore"})
  try {
    // Chrome picks a free port and writes it into its profile once it listens. A busy Mac can take a while.
    let target
    const until = Date.now() + 60_000
    while (!target) {
      if (proc.exitCode !== null) throw new Error(`Chrome stopped (exit code ${proc.exitCode})`)
      if (Date.now() > until) throw new Error("Chrome didn't open a page within 60 seconds")
      await sleep(100)
      try {
        const port = readFileSync(join(profile, "DevToolsActivePort"), "utf8").split("\n")[0]
        target = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(t => t.type === "page")
      } catch (_) {}
    }
    const ws = new WebSocket(target.webSocketDebuggerUrl)
    await new Promise(r => ws.addEventListener("open", r))
    let id = 0
    const pending = new Map()
    ws.addEventListener("message", e => {
      const msg = JSON.parse(e.data)
      if (msg.id && pending.has(msg.id)) { pending.get(msg.id)(msg.result ?? msg.error); pending.delete(msg.id) }
    })
    const send = (method, params = {}) => new Promise(r => { const n = ++id; pending.set(n, r); ws.send(JSON.stringify({id: n, method, params})) })
    const size = (width, height) => send("Emulation.setDeviceMetricsOverride", {width, height, deviceScaleFactor: scale, mobile: touch})
    await send("Page.enable")
    await size(width, height)
    // A finger instead of a mouse: no hover, coarse pointer.
    if (touch) await send("Emulation.setTouchEmulationEnabled", {enabled: true, maxTouchPoints: 5})
    const features = dark ? [{name: "prefers-color-scheme", value: "dark"}] : [{name: "prefers-color-scheme", value: "light"}]
    await send("Emulation.setEmulatedMedia", {features})
    return {
      send, size,
      // "name=value", sent to the URL's host (a signed-in session).
      async cookie(pair, url) {
        const [name, ...rest] = pair.split("=")
        await send("Network.enable")
        await send("Network.setCookie", {name, value: rest.join("="), url})
      },
      goto: url => send("Page.navigate", {url}),
      // The expression's value (a promise is waited for); what went wrong when it failed.
      async run(expression) {
        const result = await send("Runtime.evaluate", {expression, returnByValue: true, awaitPromise: true})
        return result.result?.value ?? (result.exceptionDetails ? result : result.result?.type === "object" ? null : undefined)
      },
      async shot(path) {
        const shot = await send("Page.captureScreenshot", {format: "png"})
        writeFileSync(path, Buffer.from(shot.data, "base64"))
      },
      close() { ws.close(); proc.kill() },
    }
  } catch (error) {
    proc.kill()
    throw error
  }
}
