// Drives server/priv/mcp/app.html in a headless browser through the official
// AppBridge (host.js), with made-up tool results: the list view, ticking, the
// to-do view, a read-only URL, and a host that can't pass tool calls through.
// Screenshots go to out/. `npm install && npm run check` (docs/mcp-apps.md);
// CHROME=<path to a Chromium> if Playwright's own isn't installed.
import { chromium } from "playwright-core";
import { mkdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";

const htmlPath = process.argv[2] || fileURLToPath(new URL("../../server/priv/mcp/app.html", import.meta.url));
const outDir = process.argv[3] || fileURLToPath(new URL("./out", import.meta.url));
mkdirSync(outDir, { recursive: true });
const bundle = readFileSync(new URL("./host.bundle.js", import.meta.url), "utf8");
const appHtml = readFileSync(htmlPath, "utf8");

const today = new Date().toISOString().slice(0, 10);
const item = (id, title, extra = {}) => ({ id, title, kind: "todo", list: "Groceries", list_id: "L1", completed: false, starred: false, due_date: null, counts: { subtasks: 0, subtasks_done: 0, comments: 0 }, ...extra });
const items = [
  item("T1", "Oat milk", { due_date: today, starred: true }),
  item("T2", "Bread <b>not bold</b>", { counts: { subtasks: 2, subtasks_done: 1, comments: 1 } }),
  { ...item("T3", "Recipe ideas"), kind: "note" },
];
const detail = {
  ...items[1],
  subtasks: [{ id: "S1", title: "Sourdough", completed: true }, { id: "S2", title: "Rye", completed: false }],
  notes: [{ id: "N1", text: "Bakery:\n- [ ] ask for seeds\n- [x] bring bag", checklist: [] }],
  comments: [{ author: "Bob", text: "The corner one" }],
  links: [{ url: "https://example.com/bakery", title: "Bakery" }],
  files: [],
};
const ok = (structured) => ({ content: [{ type: "text", text: JSON.stringify(structured) }], structuredContent: structured, isError: false });

async function run({ name, readOnly = false, hostCapabilities, canWrite = !readOnly }) {
  const browser = await chromium.launch(process.env.CHROME ? { executablePath: process.env.CHROME } : {});
  const page = await browser.newPage({ viewport: { width: 560, height: 700 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await page.route("https://host.test/**", route => route.fulfill({ contentType: "text/html", body: "<!doctype html><html><body></body></html>" }));
  await page.goto("https://host.test/");
  await page.addScriptTag({ content: bundle });
  const html = readOnly ? appHtml.replace("<html>", '<html data-read-only="true">') : appHtml;
  await page.evaluate((cfg) => {
    cfg.responses = {
      update_task: (p) => ({ content: [{ type: "text", text: "{}" }], structuredContent: { updated: { id: p.arguments.task, completed: !!p.arguments.completed } }, isError: false }),
      update_subtask: (p) => ({ content: [{ type: "text", text: "{}" }], structuredContent: { updated_subtask: { id: p.arguments.subtask, completed: p.arguments.completed } }, isError: false }),
      task: () => cfg.detailResult,
    };
    return window.startHost(cfg);
  }, { html, toolName: "tasks", args: { list: "Groceries" }, result: ok({ results: items }), detailResult: ok(detail), hostCapabilities });

  const frame = page.frames()[1];
  await frame.waitForSelector("li", { timeout: 5000 }).catch(async error => {
    console.error(errors, await page.evaluate(() => window.log), await frame.locator("body").innerText());
    throw error;
  });
  const log = () => page.evaluate(() => window.log);

  // The list: title, rows, a tickable checkbox; text never drawn as HTML.
  assert.equal(await frame.textContent("h1"), "Groceries");
  assert.equal(await frame.locator("li").count(), 3);
  assert.equal(await frame.locator("b", { hasText: "not bold" }).count(), 0);
  assert.equal(await frame.evaluate(() => getComputedStyle(document.body).backgroundColor), "rgb(16, 16, 16)");
  await page.screenshot({ path: `${outDir}/${name}-list.png` });

  const first = frame.locator("li").first().locator(".check");
  if (!canWrite) {
    assert.ok(await first.isDisabled());
    if (readOnly) assert.match(await frame.textContent("main"), /read-only/);
  } else {
    await first.click();
    await frame.waitForSelector("li.done");
    const calls = (await log()).filter(([k]) => k === "tools/call");
    assert.deepEqual(calls[0][1], { name: "update_task", arguments: { task: "T1", completed: true } });
    assert.ok((await log()).some(([k, p]) => k === "update-model-context" && /completed the to-do “Oat milk”/.test(p.content[0].text)));

    // Open a to-do, then tick a subtask. Older notes are read-only.
    await frame.locator(".title.open", { hasText: "Bread" }).click();
    await frame.waitForSelector(".note");
    assert.match(await frame.textContent("main"), /Subtasks 1\/2/);
    await frame.locator("li", { hasText: "Rye" }).locator(".check").click();
    await frame.waitForFunction(() => /Subtasks 2\/2/.test(document.body.textContent));
    assert.equal(await frame.locator(".note .check").count(), 0);
    assert.equal(await frame.getByRole("button", { name: "Work on this" }).count(), 0);
    await page.screenshot({ path: `${outDir}/${name}-task.png` });
    const names = (await log()).filter(([k]) => k === "tools/call").map(([, p]) => [p.name, p.arguments]);
    assert.deepEqual(names.slice(1), [["task", { task: "T2" }], ["update_subtask", { subtask: "S2", completed: true }]]);

    // Back to the list: it shows the subtask progress made in the to-do.
    await frame.locator("button", { hasText: "‹ Groceries" }).click();
    assert.match(await frame.locator("li", { hasText: "Bread" }).textContent(), /2\/2/);

    // Expand asks for fullscreen; links open through the host.
    await frame.locator("button", { hasText: "Expand" }).click();
    await page.waitForFunction(() => window.log.some(([k]) => k === "request-display-mode"));
  }

  await page.evaluate(() => window.bridge.sendToolResult({
    content: [], structuredContent: { waiting: [{ title: "Plan a trip", reason: "Assigned" }] },
    _meta: { wxTheme: { dark: { scheme: "light", font: "Georgia, serif", bg: "#132435", link: "#445566" } } }
  }));
  await frame.getByText("Plan a trip").waitFor();
  assert.equal(await frame.getByRole("button", { name: "Work on this" }).count(), 0);
  assert.equal(await frame.evaluate(() => getComputedStyle(document.body).backgroundColor), "rgb(19, 36, 53)");
  // The person's theme: its font, and its own light or dark whatever the chat's is.
  const drawn = await frame.evaluate(() => { const s = getComputedStyle(document.body); return [s.fontFamily, getComputedStyle(document.documentElement).colorScheme, s.getPropertyValue("--link").trim()]; });
  assert.deepEqual(drawn, ["Georgia, serif", "light", "#445566"]);
  const all = await log();
  assert.ok(all.some(([k]) => k === "initialized"), "never initialized");
  assert.ok(all.some(([k, p]) => k === "size-changed" && p.height > 0), "never reported a size");
  assert.deepEqual(errors, []);
  await browser.close();
  console.log(`ok: ${name}`);
}

await run({ name: "writable" });
await run({ name: "read-only", readOnly: true });
await run({ name: "no-server-tools", hostCapabilities: { openLinks: {} }, canWrite: false });

// Every list beside one's to-dos (the open tool), filling the window or narrow.
async function runHome({ name, width, given }) {
  const browser = await chromium.launch(process.env.CHROME ? { executablePath: process.env.CHROME } : {});
  const page = await browser.newPage({ viewport: { width: width + 40, height: 700 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await page.route("https://host.test/**", (route) => route.fulfill({ contentType: "text/html", body: "<!doctype html><html><body></body></html>" }));
  await page.goto("https://host.test/");
  await page.addScriptTag({ content: bundle });
  await page.evaluate((cfg) => {
    // A small server: two lists, what's in them, and what's added.
    const lists = [{ id: "L0", title: "Inbox", inbox: true, open: 0 }, { id: "L1", title: "Groceries", open: 2 }, { id: "L2", title: "Paint", folder: "House", open: 0 }];
    const held = { today: [cfg.items[0]], L0: [], L1: cfg.items.slice(0, 2), L2: [] };
    const answer = (d) => ({ content: [{ type: "text", text: JSON.stringify(d) }], structuredContent: d, isError: false });
    window.held = held;
    const open = (ref, at = new Date()) => answer({ home: { open: ref, smart_lists: [{ name: "today", count: 1 }, { name: "tomorrow", count: 0 }, { name: "starred", count: 1 }, { name: "assigned", count: 0 }], lists, today: cfg.today, at: at.toISOString() }, results: held[ref] });
    cfg.responses = {
      open: async (p) => { const ref = p.arguments.list || "today"; if (ref === "L2") await new Promise((r) => setTimeout(r, 400)); return open(ref); },
      add_task: (p) => { if (p.arguments.title === "refused") return { content: [{ type: "text", text: "This list is full." }], isError: true }; held[p.arguments.list].push({ ...cfg.items[0], id: "N" + held[p.arguments.list].length, title: p.arguments.title, starred: false, due_date: null }); return answer({ added: held[p.arguments.list].at(-1) }); },
      update_task: (p) => { const t = held.L0.find((x) => x.id === p.arguments.task); Object.assign(t, p.arguments); if (p.arguments.due_date) held.today.push(t); return answer({ updated: t }); },
      task: (p) => answer({ ...cfg.items.find((t) => t.id === p.arguments.task), subtasks: [], comments: [], links: [], files: [] }),
    };
    if (cfg.given) cfg.result = open("today", cfg.given === "old" ? new Date(Date.now() - 86400000) : new Date());
    return window.startHost(cfg);
  }, { html: appHtml.replace("<html>", '<html data-home="true">'), toolName: "open", args: {}, items, given, width, today, displayMode: width > 600 ? "fullscreen" : "inline" });

  const frame = page.frames()[1];
  const log = () => page.evaluate(() => window.log);
  const asked = async () => (await log()).filter(([k, p]) => k === "tools/call" && p.name === "open").map(([, p]) => p.arguments);
  const title = (text) => frame.waitForFunction((t) => document.querySelector("h1")?.textContent === t, text, { timeout: 5000 });

  // A result from now is drawn as it is. None, or one from an older chat, makes it ask.
  await title("Today");
  await page.waitForTimeout(300);
  assert.equal((await asked()).length, given === "new" ? 0 : 1);
  // From Today it goes in the Inbox, due today.
  await frame.locator("#add").fill("Post the letter");
  await frame.locator("#add").press("Enter");
  await frame.locator(".title.open", { hasText: "Post the letter" }).waitFor();
  const wrote = (await log()).filter(([k, p]) => k === "tools/call" && p.name !== "open").map(([, p]) => [p.name, p.arguments]);
  assert.deepEqual(wrote, [["add_task", { list: "L0", title: "Post the letter" }], ["update_task", { task: "N0", due_date: today }]]);
  assert.equal(await frame.locator("nav svg").count(), 7);
  if (width > 600) {
    await frame.locator("button", { hasText: "Show in chat" }).click();
    await page.waitForFunction(() => window.log.some(([k, p]) => k === "request-display-mode" && p.mode === "inline"));
  }
  assert.match(await frame.textContent("nav"), /Today1Tomorrow.*Inbox.*Groceries2.*House.*Paint/);
  await page.screenshot({ path: `${outDir}/${name}-today.png` });

  // A slow list that's left for another one is never drawn over it.
  await frame.locator("nav button", { hasText: "Paint" }).click();
  await frame.locator("nav button", { hasText: "Groceries" }).click();
  await title("Groceries");
  await page.waitForTimeout(500);
  assert.equal(await frame.textContent("h1"), "Groceries");
  assert.equal(await frame.locator("nav [aria-current]").textContent(), "Groceries2");
  const inSight = await frame.evaluate(() => { const n = document.querySelector("nav").getBoundingClientRect(), b = document.querySelector("nav [aria-current]").getBoundingClientRect(); return b.left >= n.left - 1 && b.right <= n.right + 1; });
  assert.ok(inSight, "the open list is out of sight");

  // Adding, and typing on while the view is drawn again.
  await frame.locator("#add").fill("Pears");
  await frame.locator("#add").press("Enter");
  await frame.locator(".title.open", { hasText: "Pears" }).waitFor();
  assert.deepEqual((await log()).filter(([k, p]) => k === "tools/call" && p.name === "add_task").map(([, p]) => p.arguments).slice(1), [{ list: "L1", title: "Pears" }]);
  await frame.locator("#add").pressSequentially("Pl");
  await page.evaluate(() => window.held.L1.push({ ...window.held.L1[0], id: "B", title: "From Bob" }));
  await frame.evaluate(() => document.dispatchEvent(new Event("visibilitychange")));
  await frame.locator(".title.open", { hasText: "From Bob" }).waitFor();
  await page.keyboard.type("ums");
  assert.equal(await frame.inputValue("#add"), "Plums");
  // Refused: it says why, and the words are still there.
  await frame.locator("#add").fill("refused");
  await frame.locator("#add").press("Enter");
  await frame.getByText("This list is full.").waitFor();
  assert.equal(await frame.inputValue("#add"), "refused");
  await page.screenshot({ path: `${outDir}/${name}-list.png` });

  // A to-do, and back to the lists.
  await frame.locator(".title.open", { hasText: "Oat milk" }).click();
  await frame.locator("button", { hasText: "‹ Groceries" }).click();
  assert.equal(await frame.locator("nav").count(), 1);
  assert.deepEqual(errors, []);
  await browser.close();
  console.log(`ok: ${name}`);
}

await Promise.all([
  runHome({ name: "home", width: 900, given: "new" }),
  runHome({ name: "home-narrow", width: 420, given: "old" }),
  runHome({ name: "home-nothing-given", width: 900, given: null }),
]);
