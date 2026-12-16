import {addPage, unfinished} from "./wx.js"
import {current} from "./session.js"

// Right-click a link, a selection or the page: "Add to Wxnderlist" (to the
// list you used last, or the Inbox).
chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({id: "wx-add", title: "Add to Wxnderlist", contexts: ["page", "link", "selection"]})
})

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  const {lastList} = await chrome.storage.local.get("lastList")
  const conn = await current()
  if (!conn) return chrome.runtime.openOptionsPage()
  const selection = (info.selectionText || "").trim()
  const url = info.linkUrl || tab?.url || ""
  const title = selection && selection.length < 120 ? selection : info.linkUrl ? info.linkUrl : tab?.title || url
  try {
    await addPage(conn, {list: lastList || "Inbox", title, url, selection: selection.length >= 120 ? selection : ""}, unfinished)
    chrome.action.setBadgeText({text: "✓", tabId: tab?.id})
  } catch (_) {
    chrome.action.setBadgeText({text: "!", tabId: tab?.id})
  }
  setTimeout(() => chrome.action.setBadgeText({text: "", tabId: tab?.id}), 2000)
})
