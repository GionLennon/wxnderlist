// Add to Wxnderlist: one click (or ⌥⇧W) on the toolbar button.
// Reads the page (its address, what it says about itself, the selection), takes a
// snapshot of what's visible when that's turned on in the app, and hands it to the
// app's extension handler, which adds it to your Inbox like a share.

function readPage() {
  const meta = (name) => {
    const el = document.querySelector(`meta[property="${name}"], meta[name="${name}"]`);
    return el && el.content ? String(el.content).trim() : "";
  };
  let image = meta("og:image") || meta("twitter:image");
  try { if (image) image = new URL(image, document.baseURI).href; } catch (e) { image = ""; }
  return {
    url: document.URL,
    title: meta("og:title") || document.title || "",
    description: meta("og:description") || meta("description") || "",
    image,
    site: meta("og:site_name") || "",
    selection: String(window.getSelection ? window.getSelection() : "").trim(),
  };
}

// The button's tooltip says what went wrong (and the extension's console logs it).
async function explain(tabId, message) {
  console.error("Wxnderlist:", message);
  try { await browser.action.setTitle({ tabId, title: `Add to Wxnderlist — ${message}` }); } catch (e) { /* a nicety */ }
}

async function flash(tabId, text) {
  try {
    await browser.action.setBadgeText({ tabId, text });
    setTimeout(() => browser.action.setBadgeText({ tabId, text: "" }), 2000);
  } catch (e) { /* badges are a nicety */ }
}

browser.action.onClicked.addListener(async (tab) => {
  try {
    let page = { url: tab.url, title: tab.title || "", selection: "" };
    try {
      const [result] = await browser.scripting.executeScript({ target: { tabId: tab.id }, func: readPage });
      if (result && result.result) page = result.result;
    } catch (e) { /* some pages can't be read (the start page, other extensions): the address and title still are */ }

    const settings = await browser.runtime.sendNativeMessage("application.id", { type: "settings" });
    if (settings && settings.snapshot) {
      try { page.snapshot = await browser.tabs.captureVisibleTab(tab.windowId, { format: "jpeg", quality: 80 }); }
      catch (e) { /* no snapshot, still captured */ }
    }

    const reply = await browser.runtime.sendNativeMessage("application.id", { type: "capture", page });
    if (reply && reply.ok) {
      try { await browser.action.setTitle({ tabId: tab.id, title: "Add to Wxnderlist — added" }); } catch (e) {}
      await flash(tab.id, "✓");
    } else {
      await explain(tab.id, (reply && reply.error) || "Wxnderlist didn't answer. Is the app installed and opened once?");
      await flash(tab.id, "!");
    }
  } catch (e) {
    await explain(tab.id, `Couldn't reach Wxnderlist: ${e && e.message ? e.message : e}`);
    await flash(tab.id, "!");
  }
});
