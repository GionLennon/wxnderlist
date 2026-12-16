// The extension's half of bin/extension-sign-in-check: starts a sign-in, prints the approval
// page's address, reads the address the browser came back to from stdin, then finishes the
// sign-in and adds a page, as the extension does. Prints a JSON line of what happened.
import {start, finish, renew} from "./auth.js"
import {lists, addPage, call, connection} from "./wx.js"
import {createInterface} from "node:readline"

const redirect = "https://abcdefghijklmnop.chromiumapp.org/"
const begun = await start(process.argv[2], redirect, {name: "Add to Wxnderlist (Chrome)"})
console.log(JSON.stringify({approve: begun.url}))
const line = await new Promise(done => createInterface({input: process.stdin}).once("line", done))
try {
  let kept = await finish(begun, line.trim())
  const conn = connection(kept, {get: async () => kept, set: async v => { kept = v }}, renew)
  const all = await lists(conn)
  let saved = null
  const task = await addPage(conn, {list: all[0].id, title: "Read the sync article tomorrow", url: "https://example.com/sync", selection: ""}, {get: async () => saved, set: async v => { saved = v }})
  const detail = await call(conn, "task", {task: task.id})
  // Renewing works too (as an hour later).
  kept = {...kept, expiresAt: 0}
  const later = await lists(connection(kept, {get: async () => kept, set: async v => { kept = v }}, renew))
  console.log(JSON.stringify({lists: all.map(l => l.title), task: detail.title, due: detail.due_date, page: detail.page?.text || "", renewed: later.length === all.length && !!kept}))
} catch (err) {
  console.log(JSON.stringify({error: err.message}))
}
process.exit(0)
