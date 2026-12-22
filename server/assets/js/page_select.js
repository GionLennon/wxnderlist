// A selection across blocks on a to-do's page on the web (docs/architecture.md,
// "Writing on the page"). Each text block is a field of its own (page.js), so
// the browser can't select from one into the next; the page keeps a selection
// of its own instead: from a place in one block to a place in another.
//
// A place is a block and an offset: a text block's field and an offset in its
// text, a subtask's title and an offset in it, or a divider, link or file and
// 0 (before it) or 1 (after it), as WxCore's PageKeys counts them.
//
// It starts with ⌘A in a field that's all selected already (the whole page),
// Shift and an arrow at a field's edge, or a drag of the mouse out of a
// field. While it's there the page has the keyboard: Shift and the arrows
// move its end, the arrows alone put the caret at one end, ⌘C copies it as
// Markdown, ⌘X cuts it, Backspace and Delete delete it, and typing replaces
// it. The server does each change as one write (`page_delete_range`, the
// rule PageKeys.deleting follows) and works out the Markdown
// (`page_copy_range`). It's drawn here: the words in it marked over each
// field, the blocks in it shaded.

const fieldSelector = "textarea.wx-page-text, input[data-page-sub]"

// The page's blocks in order: {el, kind, id, field}.
export function units(page) {
  const out = []
  for (const el of page.querySelectorAll("textarea.wx-page-text, .wx-page-block[data-page-kind]")) {
    if (el.closest("[data-draft]")) continue
    if (el.matches("textarea")) out.push({el, kind: "text", id: el.dataset.block, field: el})
    else out.push({el, kind: el.dataset.pageKind, id: el.dataset.pageId, field: el.querySelector("input[data-page-sub]")})
  }
  return out
}

const key = u => u.kind + ":" + u.id
const size = u => (u.field ? u.field.value.length : 1)

// The unit an element is in.
function unitOf(list, el) {
  if (!el || !el.closest) return null
  const block = el.closest("textarea.wx-page-text, .wx-page-block[data-page-kind]")
  return block ? list.find(u => u.el === block) || null : null
}

// The lines of a field's text: where each starts and how long it is.
function lines(text) {
  const out = []
  let start = 0
  for (const line of text.split("\n")) {
    out.push({start, length: line.length})
    start += line.length + 1
  }
  return out
}

function lineAt(text, offset) {
  const all = lines(text)
  let i = all.findIndex(l => offset <= l.start + l.length)
  if (i < 0) i = all.length - 1
  return {all, i, column: offset - all[i].start}
}

// A place moved by an arrow: one character, or a line (into the next block at its edges).
export function step(list, place, arrow) {
  let i = list.findIndex(u => key(u) === place.key)
  if (i < 0) return place
  const u = list[i]
  const at = (j, offset) => ({key: key(list[j]), offset})
  const field = u.field ? u.field.value : null
  switch (arrow) {
    case "ArrowRight":
      return place.offset < size(u) ? at(i, place.offset + 1) : i + 1 < list.length ? at(i + 1, 0) : place
    case "ArrowLeft":
      return place.offset > 0 ? at(i, place.offset - 1) : i > 0 ? at(i - 1, size(list[i - 1])) : place
    case "ArrowDown": {
      const here = field != null ? lineAt(field, place.offset) : null
      if (here && here.i < here.all.length - 1) {
        const next = here.all[here.i + 1]
        return at(i, next.start + Math.min(here.column, next.length))
      }
      if (i + 1 >= list.length) return at(i, size(u))
      const next = list[i + 1]
      if (!next.field) return at(i + 1, 1)
      const first = lines(next.field.value)[0]
      return at(i + 1, here ? Math.min(here.column, first.length) : first.length)
    }
    case "ArrowUp": {
      const here = field != null ? lineAt(field, place.offset) : null
      if (here && here.i > 0) {
        const prev = here.all[here.i - 1]
        return at(i, prev.start + Math.min(here.column, prev.length))
      }
      if (i === 0) return at(i, 0)
      const prev = list[i - 1]
      if (!prev.field) return at(i - 1, 0)
      const all = lines(prev.field.value)
      const last = all[all.length - 1]
      return at(i - 1, last.start + (here ? Math.min(here.column, last.length) : 0))
    }
  }
  return place
}

// The two places in order, as the server takes them.
export function ordered(list, a, b) {
  const ia = list.findIndex(u => key(u) === a.key), ib = list.findIndex(u => key(u) === b.key)
  return ia < ib || (ia === ib && a.offset <= b.offset) ? [a, b, ia, ib] : [b, a, ib, ia]
}

const wire = (list, place) => {
  const u = list.find(x => key(x) === place.key)
  return {kind: u.kind, id: u.id, offset: place.offset}
}

// A copy of a field, its text laid out as the field lays it out.
function mirror(field) {
  const style = getComputedStyle(field)
  const m = document.createElement("div")
  for (const p of ["font-family", "font-size", "font-weight", "font-style", "line-height", "letter-spacing", "word-spacing",
    "text-indent", "text-transform", "padding-top", "padding-right", "padding-bottom", "padding-left",
    "border-top-width", "border-right-width", "border-bottom-width", "border-left-width", "box-sizing", "tab-size", "text-decoration"]) {
    m.style.setProperty(p, style.getPropertyValue(p))
  }
  m.style.borderStyle = "solid"
  m.style.borderColor = "transparent"
  m.style.whiteSpace = field.matches("textarea") ? "pre-wrap" : "pre"
  m.style.overflowWrap = "break-word"
  m.style.overflow = "hidden"
  m.style.color = "transparent"
  m.style.margin = "0"
  m.style.width = field.offsetWidth + "px"
  m.style.height = field.offsetHeight + "px"
  return m
}

// The offset in a field's text at a point on the screen.
export function offsetAt(field, x, y) {
  const r = field.getBoundingClientRect()
  if (y < r.top) return 0
  if (y > r.bottom) return field.value.length
  const m = mirror(field)
  m.textContent = field.value
  Object.assign(m.style, {position: "fixed", left: r.left + "px", top: r.top + "px", opacity: "0", zIndex: "2147483647", pointerEvents: "auto"})
  document.body.appendChild(m)
  let at = field.value.length
  try {
    if (document.caretRangeFromPoint) {
      const range = document.caretRangeFromPoint(x, y)
      if (range && m.contains(range.startContainer)) at = range.startOffset
    } else if (document.caretPositionFromPoint) {
      const p = document.caretPositionFromPoint(x, y)
      if (p && m.contains(p.offsetNode)) at = p.offset
    }
  } finally {
    m.remove()
  }
  return Math.max(0, Math.min(at, field.value.length))
}

// Writes what `text` (a promise) gives to the clipboard, started now (Safari asks for that).
function toClipboard(text) {
  if (window.ClipboardItem && navigator.clipboard && navigator.clipboard.write) {
    const blob = text.then(t => new Blob([t], {type: "text/plain"}))
    return navigator.clipboard.write([new ClipboardItem({"text/plain": blob})]).catch(() => text.then(t => navigator.clipboard.writeText(t)))
  }
  return text.then(t => navigator.clipboard && navigator.clipboard.writeText(t))
}

// The Page hook's part: call `attach(hook)` from its mounted.
export function attach(hook) {
  const page = hook.el
  const layer = () => page.querySelector(".wx-page-range-layer")
  hook.range = null
  // Characters typed while a change is on its way: they go in once it's back.
  hook.typedAhead = null

  const list = () => units(page)

  const draw = () => {
    const l = layer()
    page.querySelectorAll(".wx-in-range").forEach(el => el.classList.remove("wx-in-range"))
    document.documentElement.classList.toggle("wx-page-ranging", !!hook.range)
    if (!l) return
    l.replaceChildren()
    if (!hook.range) return
    const all = list()
    const [a, b, ia, ib] = ordered(all, hook.range.anchor, hook.range.focus)
    if (ia < 0 || ib < 0) return clear()
    const base = l.getBoundingClientRect()
    for (let i = ia; i <= ib; i++) {
      const u = all[i]
      const from = i === ia ? a.offset : 0
      const to = i === ib ? b.offset : size(u)
      if (!u.field) {
        if (from === 0 && to >= 1) u.el.classList.add("wx-in-range")
        continue
      }
      if (u.kind === "subtask" && from === 0 && to >= size(u) && ia !== ib) u.el.classList.add("wx-in-range")
      const text = u.field.value
      // A line left at its very end, or one reached only at its start: nothing of it is in.
      if (to <= from && !(ia !== ib && i !== ia && i !== ib)) continue
      const r = u.field.getBoundingClientRect()
      const m = mirror(u.field)
      Object.assign(m.style, {position: "absolute", left: r.left - base.left + "px", top: r.top - base.top + "px"})
      m.className = "wx-range-text"
      const mark = document.createElement("span")
      mark.className = "wx-range-mark"
      // An empty line in the middle shows as a sliver, so it's seen to be in.
      mark.textContent = text.slice(from, to) || (i !== ia && i !== ib ? " " : "")
      m.append(document.createTextNode(text.slice(0, from)), mark, document.createTextNode(text.slice(to)))
      l.appendChild(m)
    }
  }

  const clear = () => {
    hook.range = null
    draw()
  }

  // The caret at a place: in its field, or (on a divider, link or file) the field next to it.
  const caretAt = place => {
    const all = list()
    let i = all.findIndex(u => key(u) === place.key)
    if (i < 0) return
    let offset = place.offset
    if (!all[i].field) {
      const forward = place.offset >= 1
      let j = i
      while (j >= 0 && j < all.length && !all[j].field) j += forward ? 1 : -1
      if (j < 0 || j >= all.length) return
      i = j
      offset = forward ? 0 : size(all[j])
    }
    const field = all[i].field
    field.focus()
    field.setSelectionRange(offset, offset)
  }

  // The selection set (or moved). Back within one field, it's that field's own.
  const set = (anchor, focus) => {
    if (anchor.key === focus.key) {
      const u = list().find(x => key(x) === anchor.key)
      if (u && u.field) {
        clear()
        u.field.focus()
        const [s, e] = [Math.min(anchor.offset, focus.offset), Math.max(anchor.offset, focus.offset)]
        u.field.setSelectionRange(s, e, focus.offset < anchor.offset ? "backward" : "forward")
        return
      }
    }
    hook.range = {anchor, focus}
    // The page has the keyboard (the field it started in saves as it lets go).
    if (document.activeElement !== page) page.focus({preventScroll: true})
    draw()
  }

  const all = () => {
    const l = list()
    if (l.length === 0) return
    set({key: key(l[0]), offset: 0}, {key: key(l[l.length - 1]), offset: size(l[l.length - 1])})
  }

  const ends = () => {
    const l = list()
    const [a, b] = ordered(l, hook.range.anchor, hook.range.focus)
    return {from: wire(l, a), to: wire(l, b), first: a, last: b}
  }

  const copy = () => {
    const {from, to} = ends()
    toClipboard(new Promise(resolve => hook.pushEvent("page_copy_range", {from, to}, reply => resolve((reply && reply.markdown) || ""))))
  }

  // Deletes the selection (and puts `text` in its place); `cut`: copies it first.
  const replace = (text, {cut = false, paste = null} = {}) => {
    const {from, to, first} = ends()
    clear()
    hook.typedAhead = ""
    let copied = null
    const done = new Promise(resolve => {
      hook.pushEvent("page_delete_range", {from, to, text, copy: cut}, reply => {
        resolve(reply)
        if (cut) copied((reply && reply.markdown) || "")
      })
    })
    if (cut) toClipboard(new Promise(resolve => { copied = resolve }))
    done.then(reply => {
      requestAnimationFrame(() => {
        const field = reply && reply.focus && document.getElementById(reply.focus)
        if (field) {
          field.focus()
          const at = Math.min(reply.caret ?? field.value.length, field.value.length)
          field.setSelectionRange(at, at)
        } else {
          caretAt(first)
        }
        const ahead = hook.typedAhead
        hook.typedAhead = null
        const now = document.activeElement
        if (now && now.matches && now.matches(fieldSelector)) {
          if (ahead) {
            now.setRangeText(ahead, now.selectionStart, now.selectionEnd, "end")
            now.dispatchEvent(new Event("input", {bubbles: true}))
          }
          if (paste != null) {
            // Lines pasted go in as a paste there (Markdown makes its blocks: page.js).
            const data = new DataTransfer()
            data.setData("text/plain", paste)
            now.dispatchEvent(new ClipboardEvent("paste", {clipboardData: data, bubbles: true, cancelable: true}))
          }
        }
      })
    })
  }

  const isMac = /Mac|iPhone|iPad/.test(navigator.platform)
  const command = e => (isMac ? e.metaKey : e.ctrlKey)
  const arrows = ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]

  page.addEventListener("keydown", e => {
    if (e.isComposing) return
    // Typed while a change is on its way: kept for when it's back.
    if (hook.typedAhead != null && e.target === page) {
      if (e.key.length === 1 && !command(e) && !e.altKey) hook.typedAhead += e.key
      e.preventDefault()
      e.stopPropagation()
      return
    }

    if (!hook.range) {
      const field = e.target
      if (!(field instanceof HTMLElement) || !field.matches(fieldSelector)) return
      const u = unitOf(list(), field)
      if (!u) return
      const len = field.value.length
      const startAt = field.selectionStart, endAt = field.selectionEnd
      const backward = field.selectionDirection === "backward"
      if (command(e) && !e.shiftKey && !e.altKey && e.key.toLowerCase() === "a") {
        // ⌘A again (the field's all selected already): the whole page.
        if (startAt === 0 && endAt === len) {
          e.preventDefault()
          e.stopPropagation()
          all()
        }
        return
      }
      if (!e.shiftKey || command(e) || e.altKey || !arrows.includes(e.key)) return
      const forward = e.key === "ArrowRight" || e.key === "ArrowDown"
      // At the field's edge, the selection goes on into the next (or previous) block.
      if (forward && endAt === len && (startAt === endAt || !backward)) {
        e.preventDefault()
        e.stopPropagation()
        const l = list()
        const focus = step(l, {key: key(u), offset: len}, e.key)
        if (focus.key !== key(u)) set({key: key(u), offset: startAt}, focus)
      } else if (!forward && startAt === 0 && (startAt === endAt || backward)) {
        e.preventDefault()
        e.stopPropagation()
        const l = list()
        const focus = step(l, {key: key(u), offset: 0}, e.key)
        if (focus.key !== key(u)) set({key: key(u), offset: endAt}, focus)
      }
      return
    }

    // The page has the selection: its keys.
    if (command(e) && !e.altKey && (e.key === "k" || e.key === "K")) return
    e.stopPropagation()
    if (e.key === "Shift" || e.key === "Meta" || e.key === "Control" || e.key === "Alt") return
    const k = e.key.toLowerCase()
    if (command(e) && !e.altKey) {
      if (k === "a") all()
      else if (k === "c") copy()
      else if (k === "x") replace("", {cut: true})
      else if (k === "v") return
      e.preventDefault()
      return
    }
    e.preventDefault()
    if (arrows.includes(e.key)) {
      if (e.shiftKey) return set(hook.range.anchor, step(list(), hook.range.focus, e.key))
      const {first, last} = ends()
      clear()
      return caretAt(e.key === "ArrowLeft" || e.key === "ArrowUp" ? first : last)
    }
    if (e.key === "Escape") {
      const focus = hook.range.focus
      clear()
      return caretAt(focus)
    }
    if (e.key === "Backspace" || e.key === "Delete") return replace("")
    if (e.key === "Enter") return replace("\n")
    if (e.key.length === 1 && !e.altKey) return replace(e.key)
  }, true)

  // Pasting over the selection: words go in its place; lines are pasted where it was.
  page.addEventListener("paste", e => {
    if (!hook.range) return
    e.preventDefault()
    e.stopPropagation()
    const text = (e.clipboardData && e.clipboardData.getData("text/plain")) || ""
    if (/[\r\n]/.test(text)) replace("", {paste: text})
    else replace(text)
  }, true)
  // Copy and Cut from the browser's menu.
  page.addEventListener("copy", e => { if (hook.range) { e.preventDefault(); copy() } }, true)
  page.addEventListener("cut", e => { if (hook.range) { e.preventDefault(); replace("", {cut: true}) } }, true)

  // The mouse: dragging out of a field carries the selection on.
  let drag = null
  page.addEventListener("mousedown", e => {
    if (e.button !== 0) return
    if (hook.range) clear()
    const field = e.target instanceof HTMLElement && e.target.matches(fieldSelector) ? e.target : null
    const u = field && unitOf(list(), field)
    drag = u ? {key: key(u), field, anchor: null} : null
  })
  const move = e => {
    if (!drag || !(e.buttons & 1)) return
    const l = list()
    let u = unitOf(l, document.elementFromPoint(e.clientX, e.clientY))
    if (!u) {
      // Between blocks: the first one below the pointer, else the last.
      u = l.find(x => x.el.getBoundingClientRect().bottom >= e.clientY) || l[l.length - 1]
      if (!u || !page.contains(u.el)) return
    }
    if (key(u) === drag.key && !hook.range) return
    if (drag.anchor == null) {
      const f = drag.field
      drag.anchor = f.selectionDirection === "backward" ? f.selectionEnd : f.selectionStart
    }
    const ia = l.findIndex(x => key(x) === drag.key), iu = l.indexOf(u)
    const offset = u.field ? offsetAt(u.field, e.clientX, e.clientY) : iu > ia ? 1 : 0
    const anchor = {key: drag.key, offset: drag.anchor}
    if (key(u) === drag.key && u.field) {
      // Back in the field it started in.
      hook.range = {anchor, focus: {key: key(u), offset}}
      return draw()
    }
    set(anchor, {key: key(u), offset})
  }
  document.addEventListener("mousemove", move)
  const up = () => { drag = null }
  document.addEventListener("mouseup", up)
  hook.detach = () => {
    document.removeEventListener("mousemove", move)
    document.removeEventListener("mouseup", up)
    document.documentElement.classList.remove("wx-page-ranging")
  }
  // A click elsewhere on the screen lets it go.
  const away = e => { if (hook.range && !page.contains(e.target)) clear() }
  document.addEventListener("mousedown", away)
  const detach = hook.detach
  hook.detach = () => { detach(); document.removeEventListener("mousedown", away) }

  // Redrawn from the server: drawn again where the blocks are now (gone ones end it).
  hook.redrawRange = () => {
    if (!hook.range) return
    const l = list().map(key)
    if (!l.includes(hook.range.anchor.key) || !l.includes(hook.range.focus.key)) return clear()
    draw()
  }
  hook.selectPage = all
}
