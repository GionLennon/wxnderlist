// The sign-in and its renewals, against a fake server. Needs nothing running:
//   node extension/auth.test.mjs
// With a server's address, checks the real one takes the extension's registration and
// approval request: node extension/auth.test.mjs http://localhost:4000
import assert from "node:assert/strict"
import {chosenServer, DEFAULT_SERVER, origin, start, finish, renew} from "./auth.js"
import {call, lists, connection, SIGNED_OUT} from "./wx.js"

assert.equal(origin("wx.example.org"), "https://wx.example.org")
assert.equal(origin(" https://wx.example.org/settings "), "https://wx.example.org")
assert.equal(origin("http://localhost:4000/"), "http://localhost:4000")
// The address field shows: what's typed, and never Wxnderlist's server.
assert.equal(chosenServer(false, "wx.example.org"), DEFAULT_SERVER)
assert.equal(chosenServer(true, "wx.example.org"), "https://wx.example.org")
assert.throws(() => chosenServer(true, " "), /Type your server's address/)
assert.throws(() => chosenServer(true, "my server"), /isn't a server's address/)

const redirect = "https://abcdefgh.chromiumapp.org/"
const real = process.argv[2]

if (real) {
  const begun = await start(origin(real), redirect)
  // The approval page takes it: a signed-out browser is sent to sign in, not refused.
  const res = await fetch(begun.url, {redirect: "manual"})
  assert.ok([200, 302].includes(res.status), `the approval page said ${res.status}`)
  if (res.status === 302) assert.match(res.headers.get("location"), /sign_in/)
  // A made-up code is refused with the server's own words.
  await assert.rejects(finish(begun, `${redirect}?code=nope&state=${begun.state}&iss=${encodeURIComponent(begun.meta.issuer)}`), /invalid_grant/)
  console.log("extension sign-in ok against", begun.meta.issuer)
  process.exit(0)
}

// A fake server: discovery, registration, tokens (an hour, renewable once each), and MCP.
const issuer = "https://wx.example.org"
let tokens = {}, refreshes = {}, seq = 0, revoked = false, calls = []
const fake = async (url, opts = {}) => {
  const u = new URL(url)
  const reply = (status, body) => ({ok: status < 300, status, json: async () => body})
  if (u.pathname === "/.well-known/oauth-authorization-server")
    return reply(200, {issuer, authorization_endpoint: issuer + "/oauth/authorize", token_endpoint: issuer + "/oauth/token", registration_endpoint: issuer + "/oauth/register", revocation_endpoint: issuer + "/oauth/revoke"})
  if (u.pathname === "/oauth/register") {
    const body = JSON.parse(opts.body)
    assert.deepEqual(body.redirect_uris, [redirect])
    assert.equal(body.token_endpoint_auth_method, "none")
    return reply(201, {client_id: "wx_client"})
  }
  if (u.pathname === "/oauth/token") {
    const p = new URLSearchParams(opts.body)
    assert.equal(p.get("client_id"), "wx_client")
    assert.equal(p.get("resource"), issuer + "/mcp")
    if (p.get("grant_type") === "authorization_code") {
      if (p.get("code") !== "good" || p.get("code_verifier").length < 43) return reply(400, {error: "invalid_grant"})
    } else if (revoked || !refreshes[p.get("refresh_token")]) {
      return reply(400, {error: "invalid_grant"})
    } else {
      delete refreshes[p.get("refresh_token")]
    }
    const access = "a" + ++seq, refresh = "r" + seq
    tokens[access] = true; refreshes[refresh] = true
    return reply(200, {access_token: access, refresh_token: refresh, expires_in: 3600, scope: "wx:read wx:write"})
  }
  if (u.pathname === "/mcp") {
    const token = (opts.headers.authorization || "").replace("Bearer ", "")
    calls.push(token)
    if (!tokens[token] || revoked) return reply(401, {})
    return reply(200, {result: {content: [{text: JSON.stringify({lists: [{id: "2", title: "Trip"}, {id: "1", title: "Inbox"}]})}]}})
  }
  throw new Error("unexpected " + url)
}
globalThis.fetch = fake

const begun = await start(issuer, redirect)
const asked = new URL(begun.url)
assert.equal(asked.origin + asked.pathname, issuer + "/oauth/authorize")
assert.equal(asked.searchParams.get("scope"), "wx:read wx:write offline_access")
assert.equal(asked.searchParams.get("code_challenge_method"), "S256")
assert.equal(asked.searchParams.get("code_challenge").length, 43)
assert.equal(asked.searchParams.get("resource"), issuer + "/mcp")

// The answer must be for this sign-in, from this server.
await assert.rejects(finish(begun, `${redirect}?code=good&state=other`), /wasn't for this sign-in/)
await assert.rejects(finish(begun, `${redirect}?code=good&state=${begun.state}&iss=https://evil.example`), /another server/)
await assert.rejects(finish(begun, `${redirect}?error=access_denied&state=${begun.state}`), /didn't allow/)
const account = await finish(begun, `${redirect}?code=good&state=${begun.state}&iss=${encodeURIComponent(issuer)}`)
assert.equal(account.mcp, issuer + "/mcp")
assert.ok(account.accessToken && account.refreshToken)

// Calls carry the token; Inbox first.
let kept = account
const store = {get: async () => kept, set: async v => { kept = v }}
let conn = connection(account, store, renew)
assert.deepEqual((await lists(conn)).map(l => l.title), ["Inbox", "Trip"])
assert.equal(calls.at(-1), account.accessToken)

// Nearly out of time: renewed first, and the renewed account is stored.
kept = {...kept, expiresAt: Date.now() + 1000}
conn = connection(kept, store, renew)
await lists(conn)
assert.notEqual(calls.at(-1), account.accessToken)
assert.equal(calls.at(-1), kept.accessToken)

// Refused (the server forgot the token): renewed once, then it works.
delete tokens[kept.accessToken]
const before = kept.accessToken
await lists(conn)
assert.notEqual(kept.accessToken, before)

// Offline, or the server is down: an error, and still signed in.
for (const broken of [async () => { throw new TypeError("Failed to fetch") }, async () => ({ok: false, status: 503, json: async () => ({})})]) {
  kept = {...kept, expiresAt: Date.now() + 1000}
  const expiring = kept
  conn = connection(kept, store, account => renew(account, broken))
  await assert.rejects(call(conn, "lists"), /Failed to fetch|said 503/)
  assert.equal(kept, expiring)
}
conn = connection(kept, store, renew)
await lists(conn)

// Disconnected in Settings: renewing fails, so it says to sign in, and the account is gone.
revoked = true
await assert.rejects(call(conn, "lists"), new RegExp(SIGNED_OUT.replace(/[().]/g, "\\$&")))
assert.equal(kept, null)
console.log("extension sign-in ok")
