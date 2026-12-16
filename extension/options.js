import {chosenServer, start, finish} from "./auth.js"
import {lists, NO_LISTS} from "./wx.js"
import {current, store} from "./session.js"

const $ = id => document.getElementById(id)

async function show() {
  const account = await store.get()
  const {mcpURL} = await chrome.storage.local.get("mcpURL")
  $("signed-in").hidden = !account && !mcpURL
  $("signed-out").hidden = !!(account || mcpURL)
  if (account) $("who").textContent = `Signed in to ${new URL(account.server).host}.`
  else if (mcpURL) $("who").textContent = "Using an old connector link. Sign out, then sign in, to switch to signing in."
  if (account || mcpURL) {
    try {
      const all = await lists(await current())
      $("status").textContent = all.length === 0 ? NO_LISTS : `${all.length} list${all.length === 1 ? "" : "s"} to add to.`
    } catch (err) {
      $("status").textContent = err.message
    }
  }
}

// The address field shows only for another server (as in the apps: fixtures/sign_in_server.json).
$("other-server").addEventListener("click", () => {
  const shows = $("own-server").hidden
  $("own-server").hidden = !shows
  $("other-server").textContent = shows ? "Use Wxnderlist" : "Use another server…"
  $("status").textContent = ""
  if (shows) $("server").focus()
})

$("sign-in").addEventListener("submit", async e => {
  e.preventDefault()
  let server
  try { server = chosenServer(!$("own-server").hidden, $("server").value) } catch (err) { $("status").textContent = err.message; $("server").focus(); return }
  // Access to your server only (not every site).
  const granted = await chrome.permissions.request({origins: [server + "/*"]})
  if (!granted) { $("status").textContent = "The extension needs access to your server to add to-dos."; return }
  $("status").textContent = "Signing in…"
  try {
    const begun = await start(server, chrome.identity.getRedirectURL(), {name: `Add to Wxnderlist (${navigator.userAgent.includes("Firefox") ? "Firefox" : "Chrome"})`})
    const returned = await chrome.identity.launchWebAuthFlow({url: begun.url, interactive: true})
    if (!returned) throw new Error("Sign-in was closed.")
    const account = await finish(begun, returned)
    // Granted under another address (the server's own name for itself): ask for that one too.
    if (account.server !== server) await chrome.permissions.request({origins: [account.server + "/*"]})
    await store.set(account)
    await chrome.storage.local.remove("mcpURL")
    $("status").textContent = ""
    await show()
  } catch (err) {
    $("status").textContent = /did not approve|canceled|closed/i.test(err.message) ? "Sign-in was closed." : err.message
  }
})

$("sign-out").addEventListener("click", async () => {
  const account = await store.get()
  // Tell the server, so the connection goes from Settings ▸ Agents too.
  if (account?.revokeURL && account.refreshToken) {
    fetch(account.revokeURL, {method: "POST", headers: {"content-type": "application/x-www-form-urlencoded"}, body: new URLSearchParams({token: account.refreshToken, client_id: account.clientID}).toString()}).catch(() => {})
  }
  await store.set(null)
  await chrome.storage.local.remove(["mcpURL", "unfinished"])
  $("status").textContent = "Signed out."
  await show()
})

show()
