import {lists, addPage, unfinished, NO_LISTS} from "./wx.js"
import {current} from "./session.js"

const $ = id => document.getElementById(id)

async function main() {
  const {lastList} = await chrome.storage.local.get("lastList")
  const conn = await current()
  if (!conn) {
    chrome.runtime.openOptionsPage()
    window.close()
    return
  }
  const [tab] = await chrome.tabs.query({active: true, currentWindow: true})
  let selection = ""
  try {
    const [{result}] = await chrome.scripting.executeScript({target: {tabId: tab.id}, func: () => String(window.getSelection())})
    selection = (result || "").trim()
  } catch (_) {} // chrome:// pages and the like can't be read
  $("title").value = selection && selection.length < 120 ? selection : tab.title || ""
  $("url").textContent = tab.url || ""
  $("title").select()

  try {
    const all = await lists(conn)
    if (all.length === 0) $("status").textContent = NO_LISTS
    $("list").replaceChildren(...all.map(l => new Option(l.title, l.id, false, l.id === lastList)))
  } catch (e) {
    $("status").textContent = e.message
  }

  $("add").addEventListener("submit", async e => {
    e.preventDefault()
    $("go").disabled = true
    $("status").textContent = "Adding…"
    try {
      const list = $("list").value
      await addPage(conn, {list, title: $("title").value.trim(), url: tab.url, selection: selection.length >= 120 ? selection : ""}, unfinished)
      await chrome.storage.local.set({lastList: list})
      $("status").textContent = "Added."
      setTimeout(() => window.close(), 600)
    } catch (err) {
      $("status").textContent = err.message
      $("go").disabled = false
    }
  })
}

main()
