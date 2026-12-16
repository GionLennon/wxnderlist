# Add to Wxnderlist (browser extension)

Adds the page you're on, a link, or the text you selected as a to-do, with the link (and long selections) written on the to-do's page. Dates in the title work like the add field ("read this tomorrow").

- Toolbar button (or ⌥⇧W): edit the title, pick a list, Add.
- Right-click a page, link or selection: "Add to Wxnderlist" (goes to the list you used last).

It signs in to your account the way an assistant does ([docs/mcp-oauth.md](../docs/mcp-oauth.md)): Settings (the extension's options) ▸ Sign In (for your own server, **Use another server…** first, then type its address), then approve it on Wxnderlist's own sign-in page. It asks to read (to offer your lists) and write (to add the to-do), never Sharing, and stays signed in: its token renews itself (`auth.js`). Sign Out there, or disconnect it in Wxnderlist under Settings ▸ Agents.

On a Mac or iPhone, the Safari extension built into the apps does the same without signing in: it hands the page to the app (`safari-extension/`).

Install: Chrome → Extensions → Developer mode → Load unpacked → this folder. Firefox and Safari take Manifest V3 extensions too (Safari via `xcrun safari-web-extension-converter extension/`).

Tests: `node extension/auth.test.mjs` (signing in and renewing, against a fake server; add a server's address to check a real one takes the extension's requests) and `node extension/retry.test.mjs` (a capture that fails halfway and is tried again makes one to-do) need nothing running. `bin/extension-sign-in-check` signs it in end to end against the test server: a person approving it in a browser, then the extension's own code adding a page and renewing its token.
