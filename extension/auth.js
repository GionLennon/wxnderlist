// Signing in to a Wxnderlist server the way an assistant does (docs/mcp-oauth.md): the
// extension registers itself with the server, you approve it on the server's own sign-in
// page (in a popup, chrome.identity.launchWebAuthFlow), and it keeps a token that renews
// itself. It asks to read and write: reading lists the lists to pick from, writing adds the
// to-do. Nothing here needs `chrome`, so the tests run it in node with a fake fetch.

export const SCOPES = "wx:read wx:write offline_access"
export const DEFAULT_SERVER = "https://app.wxnderlist.app"

const b64url = bytes => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
const random = () => b64url(crypto.getRandomValues(new Uint8Array(32)))

// The server's address as typed ("wx.example.org", "https://wx.example.org/") → its origin.
export function origin(typed) {
  const text = String(typed || "").trim()
  const url = new URL(/^https?:\/\//i.test(text) ? text : "https://" + text)
  return url.origin
}

// Which server Sign In is for: Wxnderlist's, or with the address field showing, what's typed in
// it and never Wxnderlist's. Throws what to say when there's nothing to sign in to.
export function chosenServer(fieldShows, typed) {
  if (!fieldShows) return DEFAULT_SERVER
  if (!String(typed || "").trim()) throw new Error("Type your server's address first, like wx.example.com.")
  try { return origin(typed) } catch (_) { throw new Error("That isn't a server's address. Type one like wx.example.com.") }
}

async function json(res, what) {
  let body = {}
  try { body = await res.json() } catch (_) {}
  if (!res.ok) {
    const error = new Error(body.error_description || body.message || `${what}: the server said ${res.status}${body.error ? ` (${body.error})` : ""}.`)
    throw Object.assign(error, {status: res.status})
  }
  return body
}

// What the server says about signing in: its endpoints and the MCP address the token is for.
export async function discover(server, fetchImpl = fetch) {
  let res
  try { res = await fetchImpl(server + "/.well-known/oauth-authorization-server") } catch (_) { throw new Error(`Couldn't reach ${server}.`) }
  if (res.status === 404) throw new Error(`${server} doesn't look like a Wxnderlist server (or it's too old to sign in this way).`)
  const meta = await json(res, "Looking up the server")
  return {...meta, resource: meta.issuer + "/mcp"}
}

// Starts a sign-in: registers this extension (once per sign-in; the server forgets unused
// ones) and makes the address of the approval page. `start.state` and `start.verifier`
// come back to `finish`.
export async function start(server, redirectURI, {name = "Add to Wxnderlist", fetchImpl = fetch} = {}) {
  const meta = await discover(server, fetchImpl)
  const client = await json(await fetchImpl(meta.registration_endpoint, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: JSON.stringify({client_name: name, redirect_uris: [redirectURI], token_endpoint_auth_method: "none", grant_types: ["authorization_code", "refresh_token"], response_types: ["code"]})
  }), "Registering the extension")
  const verifier = random()
  const challenge = b64url(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)))
  const state = random()
  const url = new URL(meta.authorization_endpoint)
  for (const [k, v] of Object.entries({response_type: "code", client_id: client.client_id, redirect_uri: redirectURI, code_challenge: challenge, code_challenge_method: "S256", state, scope: SCOPES, resource: meta.resource})) url.searchParams.set(k, v)
  return {url: url.toString(), state, verifier, redirectURI, clientID: client.client_id, meta}
}

// Finishes a sign-in from the address the approval page sent the browser to. Returns the
// account to keep: the server, the MCP address and the tokens.
export async function finish(begun, returnedURL, fetchImpl = fetch) {
  const back = new URL(returnedURL)
  const p = back.searchParams
  if (p.get("error")) throw new Error(p.get("error") === "access_denied" ? "You didn't allow it." : `Sign-in failed (${p.get("error")}).`)
  if (p.get("state") !== begun.state) throw new Error("Sign-in failed: the answer wasn't for this sign-in.")
  if (p.get("iss") && p.get("iss") !== begun.meta.issuer) throw new Error("Sign-in failed: the answer came from another server.")
  const tokens = await tokenRequest(begun.meta.token_endpoint, {grant_type: "authorization_code", code: p.get("code"), code_verifier: begun.verifier, client_id: begun.clientID, redirect_uri: begun.redirectURI, resource: begun.meta.resource}, fetchImpl)
  return {server: begun.meta.issuer, mcp: begun.meta.resource, tokenURL: begun.meta.token_endpoint, revokeURL: begun.meta.revocation_endpoint, clientID: begun.clientID, ...tokens}
}

async function tokenRequest(url, params, fetchImpl) {
  const t = await json(await fetchImpl(url, {method: "POST", headers: {"content-type": "application/x-www-form-urlencoded"}, body: new URLSearchParams(params).toString()}), "Signing in")
  return {accessToken: t.access_token, refreshToken: t.refresh_token, expiresAt: Date.now() + (t.expires_in || 3600) * 1000, scope: t.scope}
}

// A fresh access token, renewing it a minute before it runs out. Null when the account can't
// be renewed any more (disconnected in Settings, or unused for 90 days): sign in again. Throws
// when that isn't known (offline, the server is down): the account is kept.
export async function renew(account, fetchImpl = fetch) {
  if (!account.refreshToken) return null
  try {
    const t = await tokenRequest(account.tokenURL, {grant_type: "refresh_token", refresh_token: account.refreshToken, client_id: account.clientID, resource: account.mcp}, fetchImpl)
    return {...account, ...t, refreshToken: t.refreshToken || account.refreshToken}
  } catch (error) {
    if (error.status === 400 || error.status === 401) return null
    throw error
  }
}
