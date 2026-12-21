// The window's own bars (the installed app's title bar, a phone browser's) in the theme's
// background: <meta name="theme-color"> follows what the page is drawn on.
const follow = () => {
  const app = document.getElementById("wx-app")
  const color = getComputedStyle(app || document.body).backgroundColor
  let meta = document.querySelector("meta[name=theme-color]")
  if (!meta) {
    meta = document.createElement("meta")
    meta.name = "theme-color"
    document.head.appendChild(meta)
  }
  // Nothing drawn behind the page: the browser's own colour.
  const clear = color === "transparent" || color === "rgba(0, 0, 0, 0)"
  if (clear) meta.remove()
  else if (meta.content !== color) meta.content = color
}

// Another theme or appearance is picked: LiveView writes #wx-theme again.
let watched = null
const themes = new MutationObserver(follow)
const watch = () => {
  const style = document.getElementById("wx-theme")
  if (style !== watched) {
    themes.disconnect()
    watched = style
    if (style) themes.observe(style, {childList: true, characterData: true, subtree: true})
  }
  follow()
}

window.addEventListener("DOMContentLoaded", watch)
window.addEventListener("phx:page-loading-stop", watch)
matchMedia("(prefers-color-scheme: dark)").addEventListener("change", follow)
