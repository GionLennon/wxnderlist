// Talks to Wxnderlist over MCP, as you, signed in with `auth.js`. `conn` is a connection:
// `{url, token(), renewed()}` (`connection` below makes one from the stored account). An old
// agent's long connector URL (a string) still works where a server still takes them.

// An account (or an old agent) that isn't in any list yet has nowhere to add to.
export const NO_LISTS = "There are no lists to add to yet. Make one in Wxnderlist, then try again."
export const SIGNED_OUT = "Sign in to Wxnderlist first (Settings)."

let nextId = 1

export async function call(conn, name, args = {}) {
  const old = typeof conn === "string"
  const send = async token => fetch(old ? conn : conn.url, {
    method: "POST",
    headers: {"content-type": "application/json", accept: "application/json", ...(token ? {authorization: "Bearer " + token} : {})},
    body: JSON.stringify({jsonrpc: "2.0", id: nextId++, method: "tools/call", params: {name, arguments: args}})
  })
  let res = await send(old ? null : await conn.token())
  // Renewed in the meantime, or disconnected: one more try with a renewed token.
  if (res.status === 401 && !old) {
    const token = await conn.renewed()
    if (!token) throw new Error(SIGNED_OUT)
    res = await send(token)
  }
  if (res.status === 401) throw new Error(old ? "That URL doesn't work any more. Sign in instead (Settings)." : SIGNED_OUT)
  if (!res.ok) throw new Error(res.status === 404 ? "That URL doesn't work any more." : `The server said ${res.status}.`)
  const reply = await res.json()
  if (reply.error) throw new Error(reply.error.message || "Something went wrong.")
  const result = reply.result || {}
  const text = (result.content || []).map(c => c.text).join("")
  if (result.isError) throw new Error(text || "Something went wrong.")
  try { return JSON.parse(text) } catch (_) { return text }
}

// Your lists, Inbox first, for the picker.
export async function lists(conn) {
  const reply = await call(conn, "lists")
  const all = (reply.lists || []).filter(l => l.id)
  return all.sort((a, b) => (b.title === "Inbox") - (a.title === "Inbox"))
}

// Adds the web page (or the selected text) as a to-do, with the link written on the to-do's page.
// That's two calls. `unfinished` (get, set) keeps the to-do's id until both are done, so trying
// the same capture again finishes that to-do instead of adding a second one.
export async function addPage(conn, {list, title, url, selection}, unfinished) {
  const capture = JSON.stringify([typeof conn === "string" ? conn : conn.url, list, title, url, selection])
  const before = await unfinished.get()
  const again = before?.capture === capture
  let task = again ? before.task : null
  if (!task) {
    const added = await call(conn, "add_task", {list, title, literal: false})
    task = added.added || added
    if (task.id) await unfinished.set({capture, task: {id: task.id, title: task.title, due_date: task.due_date}})
  }
  const text = [selection, url].filter(Boolean).join("\n\n")
  // The answer to the first try may be what got lost: it's written already then.
  const written = async () => ((await call(conn, "task", {task: task.id})).page?.text || "").includes(url || selection)
  if (text && task.id && !(again && await written())) await call(conn, "write_page", {task: task.id, text})
  await unfinished.set(null)
  return task
}

// Where the extension keeps it (the popup closes, the worker sleeps).
export const unfinished = {
  get: async () => (await chrome.storage.local.get("unfinished")).unfinished,
  set: value => value ? chrome.storage.local.set({unfinished: value}) : chrome.storage.local.remove("unfinished")
}

// The stored sign-in as a connection, renewing (and storing) its token as it goes.
// `store` is {get, set} for the account: chrome.storage.local in the extension.
export function connection(account, store, renewImpl) {
  let current = account
  const renewed = async () => {
    const next = await renewImpl(current)
    current = next
    await store.set(next)
    return next?.accessToken || null
  }
  return {
    url: account.mcp,
    token: async () => (current && current.expiresAt - Date.now() > 60_000 ? current.accessToken : await renewed()),
    renewed
  }
}
