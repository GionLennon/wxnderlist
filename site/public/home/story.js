const q = (s) => document.querySelector(s),
  id = (s) => document.getElementById(s),
  reduced = matchMedia("(prefers-reduced-motion: reduce)").matches
const icon = (d) => '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="' + d + '"/></svg>'
const portraits = {
  ann: '<img class="avatar" alt="Me" src="/home/ann.jpg">',
  bea: '<img class="avatar" alt="List member" src="/home/bea.jpg">',
  pico: picoFace
    .replace('class="face"', 'class="avatar bot" role="img"')
    .replace(
      "<rect/><rect/>",
      '<rect x="6.4" y="7.65" width="1.9" height="3.8" rx=".95"/><rect x="11.7" y="7.65" width="1.9" height="3.8" rx=".95"/>',
    ),
}
// Wxlist 212:584, 20px icons. Pause and mute are companion states.
const wxPaths = {
  plus: "M2.5 10H17.5M10 2.5V17.5",
  mic: "M3 9C3 10.8565 3.7375 12.637 5.05025 13.9497C6.36301 15.2625 8.14348 16 10 16M10 16C11.8565 16 13.637 15.2625 14.9497 13.9497C16.2625 12.637 17 10.8565 17 9M10 16V18.5M10 1.5C12.2 1.5 13.3 2.6 13.3 4.8V9.2C13.3 11.4 12.2 12.5 10 12.5C7.8 12.5 6.7 11.4 6.7 9.2V4.8C6.7 2.6 7.8 1.5 10 1.5Z",
  "play.fill":
    "M4.5 3.49999C4.5 2.16666 5.1 1.83332 6.3 2.49999L17 8.99999C18 9.66666 18 10.3333 17 11L6.3 17.5C5.1 18.1667 4.5 17.8333 4.5 16.5V3.49999Z",
  "speaker.wave.2":
    "M14.5 7.50001C15.5 9.16667 15.5 10.8333 14.5 12.5M17 5.50001C19 8.50001 19 11.5 17 14.5M2 8.50001C2 7.50001 2.5 7.00001 3.5 7.00001H5C5.66667 7.00001 6.26667 6.76667 6.8 6.30001L10 3.50001C11 2.63334 11.5 2.86667 11.5 4.20001V15.8C11.5 17.1333 11 17.3667 10 16.5L6.8 13.7C6.26667 13.2333 5.66667 13 5 13H3.5C2.5 13 2 12.5 2 11.5V8.50001Z",
  xmark: "M4 4L16 16M4 16L16 4",
  "arrow.clockwise":
    "M17 8C16.604 6.898 15.982 5.943 15.133 5.136C14.284 4.329 13.299 3.756 12.178 3.417C11.057 3.078 9.92001 3.009 8.76601 3.21C7.61201 3.41 6.56501 3.86 5.62501 4.558C4.68401 5.256 3.95101 6.128 3.42501 7.174C2.89801 8.22 2.63501 9.329 2.63501 10.5C2.63501 11.671 2.89801 12.78 3.42501 13.826C3.95101 14.872 4.68401 15.744 5.62501 16.442C6.56501 17.14 7.61201 17.59 8.76601 17.79C9.92001 17.991 11.057 17.922 12.178 17.583C13.299 17.244 14.284 16.671 15.133 15.864C15.982 15.057 16.604 14.102 17 13M17.477 3V8H12.477",
}
const wxIcon = (name, cls = "") => {
  let body
  if (name === "pause")
    body =
      '<g stroke="none" fill="currentColor"><rect x="4" y="2" width="4" height="16" rx="1.5"/><rect x="12" y="2" width="4" height="16" rx="1.5"/></g>'
  else if (name === "mute") {
    const speaker = wxPaths["speaker.wave.2"].slice(wxPaths["speaker.wave.2"].indexOf("M2 "))
    body =
      '<path d="' +
      speaker +
      '"/><path transform="translate(13.5 6.5) scale(.35)" stroke-width="4.285714" d="' +
      wxPaths.xmark +
      '"/>'
  } else
    body = '<path fill="' + (name === "play.fill" ? "currentColor" : "none") + '" d="' + wxPaths[name] + '"/>'
  return '<svg class="' + cls + '" viewBox="0 0 20 20" aria-hidden="true">' + body + "</svg>"
}
let audio,
  sound = false
function ping(high = false) {
  if (!sound) return
  for (const [i, hz] of (high ? [740, 1109] : [523, 784]).entries()) {
    const osc = audio.createOscillator(),
      gain = audio.createGain(),
      s = audio.currentTime + i * 0.065
    osc.frequency.value = hz
    gain.gain.setValueAtTime(0, s)
    gain.gain.linearRampToValueAtTime(0.066, s + 0.012)
    gain.gain.exponentialRampToValueAtTime(0.0001, s + 0.34)
    osc.connect(gain).connect(audio.destination)
    osc.start(s)
    osc.stop(s + 0.35)
  }
}
function audioLabel() {
  id("audio").innerHTML = wxIcon(sound ? "speaker.wave.2" : "mute")
  id("audio").setAttribute("aria-pressed", sound)
  id("audio").setAttribute("aria-label", "Sound")
}
id("audio").onclick = () => {
  audio ??= new AudioContext()
  audio.resume()
  sound = !sound
  audioLabel()
  ping(true)
}
audioLabel()
function task(name, face = "", state = "", change) {
  if (!change)
    change = (el, btn) => {
      if (!sample.contains(el)) return
      const header = sample.querySelector("h4")
      const before = [...sample.querySelectorAll(".todo,h4,.party-lines")]
        .filter((c) => c.offsetHeight)
        .map((c) => [c, c.offsetTop])
      if (el.classList.contains("done")) sampleDone.prepend(el)
      else if (el.classList.contains("starred")) sample.firstElementChild.after(el)
      else sample.insertBefore(el, sample.querySelector(".todo:not(.starred,.done)") || header)
      header.hidden = !sampleDone.childElementCount
      ;(sampleDone.hidden && sampleDone.contains(el) ? sampleToggle : btn).focus({ preventScroll: true })
      if (!reduced)
        for (const [e, y] of before)
          e.animate([{ transform: "translateY(" + (y - e.offsetTop) + "px)" }, { transform: "none" }], {
            duration: 380,
            easing: "ease-out",
          })
    }
  const item = document.createElement("div")
  item.className = "todo " + state
  item.innerHTML =
    '<button class="check">' +
    icon(paths[3]) +
    '</button><span class="task"></span>' +
    (portraits[face] || "") +
    '<button class="star">' +
    groceryStar.replace('class="star"', 'class="plain-star"') +
    priorityRibbon +
    "</button>"
  item.querySelector(".task").textContent = name
  item.querySelectorAll("button").forEach((btn, i) => {
    const key = i ? "starred" : "done"
    btn.setAttribute("aria-label", (i ? "Star " : "Complete ") + name)
    btn.setAttribute("aria-pressed", item.classList.contains(key))
    btn.onclick = () => {
      const yes = item.classList.toggle(key)
      btn.setAttribute("aria-pressed", yes)
      if (yes) ping(i)
      change?.(item, btn)
    }
  })
  return item
}
function listTitle(name, pico = false) {
  return (
    '<h3><span class="emoji">' +
    name.split(" ")[0] +
    '</span><span class="listname">' +
    name.slice(name.indexOf(" ") + 1) +
    '</span><span class="faces">' +
    portraits.ann +
    portraits.bea +
    (pico ? portraits.pico : "") +
    "</span></h3>"
  )
}
const chevron = '<svg class="chevron" aria-hidden="true" viewBox="0 0 12 12"><path d="M2 4l4 4 4-4"/></svg>'
function completedToggle(list, rows, onToggle) {
  const button = document.createElement("button")
  button.type = "button"
  button.innerHTML = chevron + "Completed"
  button.setAttribute("aria-controls", rows.id)
  button.setAttribute("aria-expanded", "true")
  button.onclick = () => {
    rows.hidden = !rows.hidden
    button.setAttribute("aria-expanded", !rows.hidden)
    onToggle?.()
  }
  list.querySelector("h4").replaceChildren(button)
  return button
}
function basket() {
  const b = id("basket")
  b.innerHTML =
    listTitle("🍕 Pizza night") +
    '<form class="add"><button aria-label="Add task">' +
    wxIcon("plus", "plus") +
    '</button><input maxlength="60" placeholder="Add a to-do…" aria-label="Add a to-do" required autocomplete="off">' +
    wxIcon("mic", "mic") +
    '</form><div class="pending"></div><h4></h4><div id="finished" class="finished"></div>'
  const active = b.querySelector(".pending"),
    done = b.querySelector(".finished"),
    input = b.querySelector("input")
  const heading = b.querySelector("h4"),
    toggle = completedToggle(b, done)
  const count = () => {
    heading.hidden = !done.childElementCount
  }
  function move(el, btn) {
    const pos = [...b.querySelectorAll(".todo")].map((e) => [e, e.offsetTop])
    if (el.classList.contains("done")) done.prepend(el)
    else if (el.classList.contains("starred")) active.prepend(el)
    else active.insertBefore(el, active.querySelector(".todo:not(.starred)"))
    count()
    ;(done.hidden && done.contains(el) ? toggle : btn)?.focus({ preventScroll: true })
    if (!reduced)
      for (const [e, y] of pos)
        e.animate([{ transform: "translateY(" + (y - e.offsetTop) + "px)" }, { transform: "none" }], {
          duration: 380,
          easing: "ease-out",
        })
  }
  for (const name of ["Make the dough", "Chill the drinks", "Set the table", "Pick up basil"])
    active.append(task(name, "", name === "Make the dough" ? "starred" : "", move))
  done.append(task("Buy burrata", "bea", "done", move))
  count()
  b.querySelector("form").onsubmit = (e) => {
    e.preventDefault()
    if (input.value.trim()) {
      move(task(input.value.trim(), "", "", move))
      input.value = ""
      b.scrollTop = 0
    }
    input.focus()
  }
  b.scrollTop = 0
}
id("reset-list").onclick = basket
basket()
const sample = q(".sample")
sample.innerHTML = listTitle("🎨 Living room")
sample.append(
  task("Pick a paint color", "ann", "starred"),
  task("Borrow a ladder", "bea"),
  task("Move the sofa"),
  task("Tape the edges"),
)
sample.insertAdjacentHTML(
  "beforeend",
  '<h4></h4><div id="sample-done"></div><div class="party-lines" aria-hidden="true"></div>',
)
const sampleDone = id("sample-done"),
  sampleToggle = completedToggle(sample, sampleDone)
sampleDone.append(task("Get paint samples", "bea", "done"))
sample.lastElementChild.innerHTML = "<i></i>".repeat(8)
const decks = [
  ["🏡 Home", "Water the plants", "Fold the laundry", "Hang the prints"],
  ["🍕 Pizza night", "Make the dough", "Buy burrata", "Chill the drinks"],
  ["🌿 Garden", "Plant the mint", "Pick tomatoes", "Trim the hedge"],
]
const cards = decks.map(([title, a, b, c], i) => {
  const [emoji, ...words] = title.split(" ")
  const card = document.createElement("div")
  card.className = "mini list"
  card.innerHTML =
    '<button class="pick" aria-label="Show ' +
    title +
    '"><span class="pick-emoji"><span>' +
    emoji +
    "</span></span><span>" +
    words.join(" ") +
    "</span></button>"
  if (i === 1)
    card
      .querySelector(".pick")
      .insertAdjacentHTML(
        "beforeend",
        '<span class="faces" aria-hidden="true">' + portraits.ann + portraits.bea + "</span>",
      )
  card.append(
    task(a, i === 1 ? "ann" : "", i === 1 ? "starred" : ""),
    task(b, i === 1 ? "bea" : ""),
    task(c, "", i === 0 ? "done" : ""),
  )
  id("pile").append(card)
  card.querySelector(".pick").onclick = () => selectCard(i)
  card.onpointerdown = (e) => {
    if (!e.target.closest("button")) selectCard(i)
  }
  return card
})
function selectCard(i) {
  cards.forEach((card, j) => {
    const slot = (j - i + 4) % 3
    card.dataset.slot = slot
    card.querySelectorAll(".todo").forEach((el) => (el.inert = slot !== 1))
    card.querySelector(".pick").setAttribute("aria-pressed", j === i)
  })
}
selectCard(1)
const party = id("party")
party.innerHTML =
  listTitle("🍕 Pizza night") +
  '<div class="dayTitle">☀️ Today</div><div class="add">' +
  q("#basket .add svg").outerHTML +
  "Add a to-do…" +
  q("#basket .mic").outerHTML +
  "</div>"
const partyRows = [
  "Buy burrata",
  "Chill the drinks",
  "Set the table",
  "Make the dough",
  "Pick up basil",
  "Water the plants",
  "Plant the mint",
].map((name, i) => {
  const r = task(name, i === 0 ? "bea" : "")
  r.inert = true
  if (i === 3 || i > 4)
    r.querySelector(".star").insertAdjacentHTML(
      "beforebegin",
      "<small>" + ["🍕 Pizza night", "🏡 Home", "🌿 Garden"][i === 3 ? 0 : i - 4] + "</small>",
    )
  if (i === 0)
    r.querySelector(".avatar").insertAdjacentHTML(
      "beforebegin",
      '<small class="replies">' + commentMetadataIcon + "<span>2</span></small>",
    )
  party.append(r)
  return r
})
party.insertAdjacentHTML("beforeend", "<h4></h4>")
partyRows[0].id = "pizza-done"
const pizzaToggle = completedToggle(party, partyRows[0], () => {
  playing = false
  cancelAnimationFrame(frame)
  player()
})
const lines = document.createElement("div")
lines.className = "party-lines"
lines.setAttribute("aria-hidden", "true")
lines.innerHTML = "<i></i>".repeat(4)
party.append(lines)
const focusRow = partyRows[0]
focusRow.classList.add("focusRow")
focusRow.insertAdjacentHTML(
  "beforeend",
  `<div class="detail-body">
 <div class="schedule"><span><svg width="16" height="16" aria-hidden="true" viewBox="0 0 16 16" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round"><path transform="translate(0 0)" stroke="currentColor" fill="none" d="M4.4 3.2h7.2q2.4 0 2.4 2.4v6.4q0 2.4-2.4 2.4h-7.2q-2.4 0-2.4-2.4v-6.4q0-2.4 2.4-2.4z m0.4-1.6v1.6m6.4-1.6v1.6m-9.2 2.4c0 0.84 0.68 1.2 2 1.2h8c1.32 0 2-0.36 2-1.2"/></svg>When</span><span>${portraits.bea}Ben</span></div>
 <div class="thread"><div>${portraits.ann}<div>Can you get two?<small>Me · Just now</small></div></div>
 <div>${portraits.bea}<div>Got them!<small>Ben · Just now</small></div></div></div>
 <div class="composer"><div><svg width="20" height="20" aria-hidden="true" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path fill-rule="nonzero" d="M2.5 10h15m-7.5-7.5v15"/></svg></div><div class="typed">Add a comment…</div><div aria-label="To-do options"><svg width="20" height="20" aria-hidden="true" viewBox="0 0 20 20" fill="currentColor" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path fill-rule="evenodd" d="M4.5 10a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z m5 0a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z m5 0a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z"/></svg></div></div>
</div>`,
)
function conversation() {
  const open = smooth(5.96, 6.6) - smooth(11.13, 11.74),
    inside = smooth(6.31, 6.69) - smooth(11.09, 11.39)
  const sent = smooth(8.13, 8.48),
    reply = smooth(9.49, 9.91)
  const field = q(".typed"),
    typing = time >= 6.8 && time < 8.13
  field.textContent = typing
    ? "Can you get two?".slice(0, Math.floor(16 * Math.min(1, (time - 6.8) / 1.07)))
    : "Add a comment…"
  field.classList.toggle("writing", typing)
  focusRow.style.setProperty("--open", open)
  fade(q(".detail-body"), inside)
  fade(q(".schedule"), inside)
  fade(q(".thread"), sent)
  q(".thread").firstElementChild.style.transform =
    "translateY(calc(" + -100 * reply + "% + " + (0.8 * (1 - sent) - 1.2 * reply) + "em))"
  const answer = q(".thread").lastElementChild
  fade(answer, smooth(9.61, 9.96))
  answer.style.transform = "translateY(" + (1 - reply) + "em) scale(" + (0.975 + 0.025 * reply) + ")"
  const count = q(".replies")
  fade(count, sent * (1 - inside))
  count.lastChild.textContent = reply > 0.4 ? "2" : "1"
  fade(focusRow.querySelector(":scope > .avatar"), 1 - inside)
  fade(party.querySelector(".add"), 1 - open)
  return open
}
const chapters = [
  "Share a list",
  "Assign a to-do",
  "Leave a comment",
  "Star what matters",
  "See what’s due today",
]
const cuts = [0, 3.8, 5.9, 14.4, 18.35, 22]
let time = 0,
  playing = false,
  editing = false,
  frame = 0,
  last,
  poster = true
const buttons = chapters.map((name, i) => {
  const b = document.createElement("button")
  b.textContent = name
  b.onclick = () => start(i)
  id("chapters").append(b)
  return b
})
const smooth = (a, b) => {
  let u = Math.max(0, Math.min(1, (time - a) / (b - a)))
  return u * u * u * (10 + u * (-15 + 6 * u))
}
const pop = (a) => smooth(a, a + 0.26) + 0.095 * (smooth(a + 0.12, a + 0.26) - smooth(a + 0.26, a + 0.48))
const fade = (el, v) => (el.style.opacity = v)
function renderParty() {
  const at = poster
    ? 0
    : Math.min(
        4,
        cuts.findLastIndex((x) => time >= x),
      )
  buttons.forEach((b, i) => {
    b.setAttribute("aria-pressed", i === at)
    b.style.setProperty("--played", (poster ? 0 : (100 * (time - cuts[i])) / (cuts[i + 1] - cuts[i])) + "%")
  })
  const day = smooth(18.95, 20.05),
    exit = smooth(18.58, 19.29),
    fold = smooth(12.74, 13.57),
    rise = smooth(15.63, 16.54)
  const add = smooth(2.12, 2.52),
    room = smooth(0.91, 1.24),
    faces = party.querySelectorAll(".faces img")
  const share = pop(0.43),
    second = pop(0.91)
  faces[0].style.transform = "translateX(" + (poster ? 0 : 1.533 * (1 - room)) + "em) scale(" + share + ")"
  faces[1].style.transform = "scale(" + (second + 0.18 * (pop(2) - smooth(2.23, 2.55))) + ")"
  fade(party.querySelector("h3"), 1 - exit)
  fade(party.querySelector(".dayTitle"), day)
  const assigned = party.querySelector(".todo .avatar")
  assigned.style.transform = "scale(" + pop(4.22) + ")"
  const open = conversation()
  fade(party.querySelector("h3"), (1 - open) * (1 - exit))
  party.style.transform = "scale(" + (1 + 0.045 * (smooth(14.4, 14.87) - smooth(15.63, 16.68))) + ")"
  const pitch = 46 / 15
  const count = 4 + add - fold
  lines.style.transform =
    "translateY(" + (6.53333 + (1 + count * (1 - day) + 3 * day) * pitch - 1 / 15) + "em)"
  fade(lines, (1 - open) * ((1 - fold) * (1 - exit) + day))
  const y = [
    4 * fold,
    add - fold + rise,
    1 + add - fold + rise,
    2 + add - fold - 2 * rise,
    3 + add - fold,
    1,
    2,
  ]
  partyRows.forEach((r, i) => {
    const up = i === 3 ? Math.sin(rise * Math.PI) : 0
    let pos = 6.53333 + y[i] * pitch + (i ? 0 : 2.8 * fold - 6.53333 * open)
    if (i === 3) pos -= 0.25 * up
    if (i > 4) pos += (1 - day) * i * 0.32
    r.style.transform = "translateY(" + pos + "em) scale(" + (1 + up * 0.028) + ")"
    r.style.zIndex = !i && open > 0 ? "5" : up > 0.001 || (!i && fold > 0 && fold < 1) ? "3" : "1"
    r.style.boxShadow = "0 .25em .75em rgba(0,0,0," + 0.15 * up + ")"
    fade(r, i > 4 ? day : i === 3 ? 1 - open : (i === 0 ? add : 1 - open) * (1 - exit))
    if (i === 0) r.classList.toggle("done", time >= 12.26)
    if (i === 3) {
      r.classList.toggle("starred", time >= 14.89)
      fade(r.querySelector("small"), day)
    }
  })
  const shown = fold * (1 - exit)
  fade(pizzaToggle.parentElement, shown)
  pizzaToggle.parentElement.inert = shown < 0.01
  if (!fold && partyRows[0].hidden) {
    partyRows[0].hidden = false
    pizzaToggle.setAttribute("aria-expanded", "true")
  }
}
function player() {
  const label = playing ? "Pause" : time >= 22 ? "Replay" : "Play"
  id("pause").innerHTML = wxIcon(playing ? "pause" : label === "Replay" ? "arrow.clockwise" : "play.fill")
  id("pause").dataset.label = label
  id("pause").setAttribute("aria-label", label)
  id("pause").disabled = editing
}
function tick(now) {
  if (!playing) return
  const old = time
  time = Math.min(22, time + Math.max(0, Math.min(0.08, (now - last) / 1000)))
  last = now
  for (const hit of [12.26, 14.89]) if (old < hit && time >= hit) ping(hit > 14)
  renderParty()
  if (time === 22) {
    playing = false
    player()
  } else frame = requestAnimationFrame(tick)
}
function edit(on) {
  editing = on
  playing = false
  cancelAnimationFrame(frame)
  for (const key of ["pizza", "editable"]) {
    const el = id(key)
    el.inert = (key === "editable") !== on
    el.classList.toggle("active", !el.inert)
  }
  id("reset-list").hidden = !on
  id("edit").textContent = on ? "Back to demo" : "Try the list"
  player()
}
function start(i) {
  edit(false)
  poster = false
  time = cuts[i]
  if (reduced) {
    time = [3.5, 5.5, 10.5, 17.2, 22][i]
    renderParty()
    player()
    return
  }
  playing = true
  last = performance.now()
  renderParty()
  player()
  frame = requestAnimationFrame(tick)
}
id("pause").onclick = () => {
  if (time >= 22 || poster) {
    poster = false
    time = 0
  }
  playing = !playing
  cancelAnimationFrame(frame)
  last = performance.now()
  player()
  if (playing) frame = requestAnimationFrame(tick)
}
id("edit").onclick = () => edit(!editing)
edit(false)
const names = ["Classic", "Notes", "Catppuccin", "Rosé Pine", "Ayu", "Everforest", "Mint", "Purple"]
const themes = id("themes")
let current = 0
names.forEach((name, i) => {
  const b = document.createElement("button")
  b.title = name
  b.setAttribute("aria-label", name)
  b.style.setProperty("--swatch", palettes[i * 2]["solid.base"])
  b.onclick = () => choose(i * 2 + (current % 2))
  q(".colors").append(b)
})
q(".mode").onclick = () => choose(current ^ 1)
function setPalette(node, index) {
  for (const [key, val] of Object.entries(palettes[index]))
    node.style.setProperty("--" + key.replace(".", "-"), val)
  node.style.setProperty("--violet", index % 2 ? "#a792f2" : "#8968df")
  node.style.setProperty("--eyes", index % 2 ? "#1d2320" : "white")
}
function paint(node, index) {
  setPalette(node, index)
  node
    .querySelectorAll(".colors button")
    .forEach((btn, i) => btn.setAttribute("aria-pressed", i === index >> 1))
  node.querySelector(".name").textContent = names[index >> 1]
  node.querySelector(".mode").setAttribute("aria-checked", Boolean(index % 2))
  updateFont(index)
}
const themeFonts = ["rounded", "grotesk", "rounded", "serif", "grotesk", "serif", "rounded", "grotesk"]
let fontOverride = null
const fonts = [...document.querySelectorAll(".typefaces input")]
function updateFont(index) {
  const fallback = themeFonts[index >> 1]
  sample.dataset.font = fontOverride || fallback
  for (const radio of fonts) radio.checked = radio.value === sample.dataset.font
  const reset = id("theme-font")
  reset.disabled = !fontOverride
  reset.textContent = fontOverride
    ? "Reset to " + fallback[0].toUpperCase() + fallback.slice(1)
    : "Theme default"
}
fonts.forEach(
  (radio) =>
    (radio.onchange = () => {
      fontOverride = radio.value
      updateFont(current)
    }),
)
id("theme-font").onclick = () => {
  fontOverride = null
  updateFont(current)
  fonts.find((r) => r.checked).focus({ preventScroll: true })
}
function presenceMode(index) {
  q(".wx-app").style.colorScheme = index % 2 ? "dark" : "light"
}
function apply(index) {
  presenceMode(index)
  id("agents").removeAttribute("style")
  agentFilm.root.getElementById("stage").classList.toggle("dark", !!(index % 2))
  id("pile").classList.toggle("dark", Boolean(index % 2))
  cards.forEach((card, i) => setPalette(card, [4, 0, 12][i] + (index % 2)))
  current = index
  themes.removeAttribute("style")
  q("footer").removeAttribute("style")
  paint(document.documentElement, index)
}
function choose(index) {
  if (index === current) return
  if (reduced || !document.startViewTransition) {
    apply(index)
    return
  }
  document.startViewTransition(() => apply(index))
}
const agentView = id("agent-view"),
  agentFilm = tripFilm(agentView, () => cancelAnimationFrame(agentFrame))
const steps = [...document.querySelectorAll(".agent-copy .chapter-list button")]
const examples = [
  [0.4, 5.72],
  [5.72, 13.56],
  [13.56, 18.22],
]
let agentFrame,
  agentTime = examples[0][0]
function selectStep(i, animate = true, sequence = false) {
  cancelAnimationFrame(agentFrame)
  const [start, end] = examples[i]
  steps.forEach((button, j) => button.setAttribute("aria-pressed", j === i))
  agentFilm.reset()
  const begin = performance.now()
  function frame(now) {
    agentTime = animate && !reduced ? Math.min(end, start + (now - begin) / 1000) : end
    steps[i].style.setProperty("--played", (100 * (agentTime - start)) / (end - start) + "%")
    agentFilm.draw(agentTime)
    if (agentTime < end) agentFrame = requestAnimationFrame(frame)
    else if (sequence && i + 1 < steps.length) selectStep(i + 1, true, true)
  }
  frame(begin)
}
steps.forEach((button, i) => (button.onclick = () => selectStep(i)))
function compactLabels(items, labels) {
  items.forEach((button, i) => {
    const full = button.textContent
    button.setAttribute("aria-label", full)
    button.innerHTML =
      '<span class="long-label">' + full + '</span><span class="short-label">' + labels[i] + "</span>"
  })
}
compactLabels(buttons, ["Share", "Assign", "Comment", "Star", "Today"])
compactLabels(steps, ["Assign", "Follow progress", "Review"])
window.addEventListener("resize", () => agentFilm.draw(agentTime))
function resetAgent() {
  cancelAnimationFrame(agentFrame)
  agentFilm.reset()
  agentTime = examples[0][0]
  steps.forEach((b, i) => {
    b.setAttribute("aria-pressed", i === 0)
    b.style.setProperty("--played", "0%")
  })
  agentFilm.draw(agentTime)
}
function playOnEntry(stage, controls, play, reset) {
  let started = false
  controls.addEventListener(
    "click",
    (e) => {
      if (e.target.closest("button")) started = true
    },
    true,
  )
  const observer = new IntersectionObserver(
    ([entry]) => {
      if (!entry.isIntersecting && started) {
        started = false
        reset()
      } else if (!started && entry.intersectionRatio >= 0.55) {
        started = true
        play()
      }
    },
    { threshold: [0, 0.55] },
  )
  observer.observe(stage)
}
if (reduced) selectStep(0, false)
else {
  resetAgent()
  playOnEntry(
    id("screen"),
    id("story"),
    () => {
      if (!editing) start(0)
    },
    () => {
      if (editing) return
      cancelAnimationFrame(frame)
      playing = false
      poster = true
      time = 0
      renderParty()
      player()
    },
  )
  playOnEntry(agentView, id("agents"), () => selectStep(0, true, true), resetAgent)
}
apply(0)
renderParty()
paint(themes, 7)
q("footer").style.cssText = id("agents").style.cssText = themes.style.cssText
agentFilm.root.getElementById("stage").classList.add("dark")

current = 7
presenceMode(current)

// On a phone there's no hover: the first tap on an avatar shows the name, a second tap opens the profile.
let lastPointer = "mouse"
document.addEventListener(
  "pointerdown",
  (e) => {
    lastPointer = e.pointerType
  },
  true,
)
document.querySelectorAll(".person").forEach((a) =>
  a.addEventListener("click", (e) => {
    if (lastPointer !== "touch" || a.classList.contains("show")) return
    e.preventDefault()
    document.querySelectorAll(".person.show").forEach((o) => o.classList.remove("show"))
    a.classList.add("show")
  }),
)
document.addEventListener("pointerdown", (e) => {
  if (!e.target.closest("footer .person"))
    document.querySelectorAll(".person.show").forEach((o) => o.classList.remove("show"))
})

import("/home/presence.js").then(({ PresenceCapsule, frame: presenceFrame }) => {
  const el = q(".wx-here-capsule"),
    container = el.parentElement
  const pupils = el.querySelectorAll(".wx-eye-pupil")
  const motion = matchMedia("(prefers-reduced-motion: reduce)")
  // Use the app's glance and blink timing, with zero avatar slots.
  const cue = { appeared: -1, viewers: [{ user: "glance", joined: 0 }] }
  let visible = false,
    raf,
    started,
    px = 0,
    py = 0,
    x = 0,
    y = 0,
    lastPointer = -Infinity
  function draw(now) {
    const t = (now - started) / 1000
    const phase = (t + 4.4) % 5.2
    const f = presenceFrame(cue, phase, motion.matches, 0)
    const tracking = now - lastPointer < 1700
    const idle = phase > 2.25 && phase < 3.65 ? 1 : 0
    x += ((tracking ? px : idle * 0.95) - x) * 0.16
    y += ((tracking ? py : idle * 0.8) - y) * 0.16
    for (const [i, eye] of f.eyes.entries()) {
      const open = eye.whiteOpacity
      if (motion.matches) pupils[i].setAttribute("cy", 11)
      else {
        if (tracking || idle || phase > 0.54) eye.pupilX = eye.cx + x * open
        pupils[i].setAttribute("cy", 11 + y * open)
      }
    }
    PresenceCapsule.draw.call({ el }, f)
    if (visible && !motion.matches) raf = requestAnimationFrame(draw)
  }
  function run() {
    cancelAnimationFrame(raf)
    started = performance.now()
    if (visible) draw(started)
  }
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting
    run()
  }).observe(container)
  motion.addEventListener("change", run)
  window.addEventListener(
    "pointermove",
    (e) => {
      if (!visible || motion.matches || e.pointerType === "touch") return
      const r = container.getBoundingClientRect()
      const dx = e.clientX - r.left - r.width / 2,
        dy = e.clientY - r.top - r.height / 2
      const distance = Math.max(50, Math.hypot(dx, dy))
      px = (1.28 * dx) / distance
      py = (1.45 * dy) / distance
      lastPointer = performance.now()
    },
    { passive: true },
  )
})
