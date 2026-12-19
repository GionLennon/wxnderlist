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
