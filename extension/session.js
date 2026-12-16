// The extension's sign-in, kept in its local storage: the account (auth.js), or an old
// agent's connector URL from before sign-in existed.
import {renew} from "./auth.js"
import {connection} from "./wx.js"

export const store = {
  get: async () => (await chrome.storage.local.get("account")).account || null,
  set: value => value ? chrome.storage.local.set({account: value}) : chrome.storage.local.remove("account")
}

// A connection to call with, or null when signed out.
export async function current() {
  const {account, mcpURL} = await chrome.storage.local.get(["account", "mcpURL"])
  if (account) return connection(account, store, renew)
  return mcpURL || null
}
