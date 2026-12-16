// A capture that fails halfway and is tried again makes one to-do, with its link once.
// Needs nothing running: node extension/retry.test.mjs
import assert from "node:assert/strict"
import {addPage} from "./wx.js"

// A server with the three tools addPage calls. `fail` (a tool's name): that call fails once,
// before it's done, or after ("lost": done, but the answer never arrives).
function server(fail, lost) {
  const tasks = []
  globalThis.fetch = async (_, {body}) => {
    const {name, arguments: args} = JSON.parse(body).params
    const failing = name === fail
    if (failing) fail = null
    if (failing && !lost) throw new Error("offline")
    const task = tasks.find(t => t.id === args.task)
    let value = {}
    if (name === "add_task") { tasks.push({id: String(tasks.length + 1), title: args.title, text: ""}); value = {added: {id: String(tasks.length)}} }
    if (name === "write_page") task.text += args.text
    if (name === "task") value = {page: {text: task.text}}
    if (failing) throw new Error("offline")
    return {ok: true, json: async () => ({result: {content: [{text: JSON.stringify(value)}]}})}
  }
  return tasks
}

const page = {list: "l", title: "Read later", url: "https://example.org", selection: "a long quote"}
for (const lost of [false, true]) {
  let kept = null
  const unfinished = {get: async () => kept, set: async value => { kept = value }}
  const tasks = server("write_page", lost)
  await assert.rejects(addPage("u", page, unfinished), /offline/)
  await addPage("u", page, unfinished)
  assert.deepEqual(tasks.map(t => t.text), ["a long quote\n\nhttps://example.org"], lost ? "answer lost" : "never arrived")
  assert.equal(kept, null)

  // Done is done: the same page added again on purpose is a second to-do, and so is another page after a failure.
  await addPage("u", page, unfinished)
  assert.equal(tasks.length, 2)
}
console.log("extension retries ok")
