// Opens a URL in headless Chrome, waits for LiveView and hooks, then saves a
// screenshot and prints the result of an optional JS expression. For checking
// the web app from scripts without touching anyone's browser.
//
//   node assets/scripts/shot.mjs <url> <out.png> [wait-ms] [js-expression]
//
// WX_SHOT_COOKIE="name=value" sends that cookie to the URL's host (a signed-in session).
// WX_SHOT_SIZE="393x852" is a phone (touch, no hover); wider than 1023 is a window with a mouse.
// WX_SHOT_DARK=1 is dark mode.
import {open, sleep} from "./chrome.mjs"

const [url, out, waitMs = "2500", expression] = process.argv.slice(2)
const [width, height] = (process.env.WX_SHOT_SIZE || "1400x850").split("x").map(Number)
const touch = width < 1024
const page = await open({width, height, touch, scale: touch ? 2 : 1, dark: !!process.env.WX_SHOT_DARK})

try {
  if (process.env.WX_SHOT_COOKIE) await page.cookie(process.env.WX_SHOT_COOKIE, url)
  await page.goto(url)
  await sleep(parseInt(waitMs, 10))
  if (expression) console.log(JSON.stringify(await page.run(expression)))
  await page.shot(out)
} finally {
  page.close()
}
