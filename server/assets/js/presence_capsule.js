// Presence on a row (app_live.ex task_row/1): when someone else has the to-do open, a 22-point
// capsule in the checkbox's colour with a pair of eyes and their 16-point avatars. WxCore's
// PresenceCapsule: the same geometry and timing, passing the same cases (fixtures/presence-capsule.json,
// test/wx_web/presence_capsule_js_test.exs). Times are seconds; a capsule is what Wx.PresenceTimeline
// keeps for the to-do: who joined and left when, when it appeared and vanished.

export const G = {
  height: 22, eyesOnly: 23, avatarX: 22, avatarSide: 16, step: 13, firstAvatar: 18, separator: 1,
  eyeCenters: [7.5, 15.25], eyeY: 11, whiteWidth: 7, whiteHeight: 10.5, closedHeight: 1.5,
  pupilWidth: 3.85, pupilHeight: 6, closedWidth: 6, title: -0.575, glance: 1.175
}
export const T = {
  appear: 0.28, appearFade: 0.16, eyesOpenFrom: 0.08, eyesOpen: 0.16, vanish: 0.22,
  join: 0.26, pop: 0.3, popFade: 0.12, leave: 0.24, leaveFade: 0.18, reducedFade: 0.15,
  glanceEnd: 0.18, closeFrom: 0.34, closed: 0.4, openFrom: 0.435, glanceDone: 0.54
}

const clamp = x => Math.min(Math.max(x, 0), 1)
const mix = (a, b, t) => a + (b - a) * t
const easeOut = t => 1 - (1 - t) ** 3
const easeIn = t => t ** 3
const easeInOut = t => (t < 0.5 ? 4 * t ** 3 : 1 - (-2 * t + 2) ** 3 / 2)
// A small overshoot (the avatars' spring).
const easeOutBack = t => 1 + 2.2 * (t - 1) ** 3 + 1.2 * (t - 1) ** 2
const smoothstep = (a, b, x) => {
  const t = clamp((x - a) / (b - a))
  return t * t * (3 - 2 * t)
}

// The capsule's width with k avatars (0: the eyes alone).
export const width = k => (k <= 0 ? G.eyesOnly : G.eyesOnly + G.firstAvatar + G.step * (k - 1))

// How many of n avatars fit in `room` points: n down to 0 (eyes alone); -1 when not even the eyes do.
export const avatarsFitting = (n, room) => {
  for (let k = n; k >= 0; k--) if (width(k) <= room) return k
  return -1
}

// What the hover and screen readers say.
export const label = names => {
  if (names.length === 0) return ""
  if (names.length === 1) return `${names[0]} has it open`
  return `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]} have it open`
}

const stays = (c, v) => v.left == null || v.left === c.vanished

// When nothing in it moves any more.
export const settlesAt = (c, reduced) => {
  let at = c.appeared + (reduced ? T.reducedFade : T.appear)
  if (c.vanished != null) at = Math.max(at, c.vanished + (reduced ? T.reducedFade : T.vanish))
  for (const v of c.viewers) {
    if (v.joined > c.appeared) at = Math.max(at, v.joined + (reduced ? T.reducedFade : T.glanceDone))
    if (!stays(c, v)) at = Math.max(at, v.left + (reduced ? T.reducedFade : T.leave))
  }
  const starts = looks(c)
  if (!reduced && starts.length) at = Math.max(at, starts[starts.length - 1] + T.glanceDone)
  return at
}

// When each look starts: the first viewer's once the capsule is in (it arrived while the list was
// open), each later viewer's as they join. In order. None for people already there (appeared 0).
const looks = c => [...(c.appeared > 0 ? [c.appeared + T.appear] : []), ...c.viewers.map(v => v.joined).filter(j => j > c.appeared)]
  .sort((a, b) => a - b)

// One look, s seconds in, starting with the pupils at `from`: glance, blink, look back.
const look = (s, from) => {
  if (s < T.glanceEnd) return { open: 1, gaze: mix(from, G.glance, easeInOut(s / T.glanceEnd)) }
  if (s < T.closeFrom) return { open: 1, gaze: G.glance }
  if (s < T.closed) return { open: 1 - easeIn((s - T.closeFrom) / (T.closed - T.closeFrom)), gaze: G.glance }
  if (s < T.openFrom) return { open: 0, gaze: G.glance }
  if (s < T.glanceDone) {
    const p = (s - T.openFrom) / (T.glanceDone - T.openFrom)
    return { open: easeOut(p), gaze: mix(G.glance, G.title, easeInOut(p)) }
  }
  return { open: 1, gaze: G.title }
}

// Where the pupils are at `now`: the latest look started, from where the earlier ones had them then.
const gazeAt = (starts, now) => {
  const started = starts.filter(s => s <= now)
  if (!started.length) return G.title
  const last = started[started.length - 1]
  return look(now - last, gazeAt(starts.filter(s => s < last), last)).gaze
}

// The eyes: openness (0 shut, 1 open) and where the pupils look (points from the white's centre).
// The latest look started leads the gaze, from wherever an earlier one had it; a blink under way finishes.
const eyesAt = (c, now, reduced) => {
  if (reduced) return { open: 1, gaze: G.title }
  let open = easeOut(clamp((now - c.appeared - T.eyesOpenFrom) / T.eyesOpen))
  const starts = looks(c)
  for (const s of starts) if (s <= now) open = Math.min(open, look(now - s, G.title).open)
  return { open, gaze: gazeAt(starts, now) }
}

// The capsule `now`: its width, scale and opacity (about its centre), the two eyes, and each avatar
// drawn (its left edge from the capsule's, its scale and opacity about its own centre). At most
// `max` avatars of those staying (the first ones); the rest give way.
export const frame = (c, now, reduced, max = Infinity) => {
  let shown = 0
  const avatars = []
  let x = G.avatarX, total = 0
  for (const v of c.viewers) {
    if (stays(c, v) && shown >= max) continue
    if (stays(c, v)) shown++
    const withCapsule = v.joined <= c.appeared
    const joining = withCapsule ? 1 : reduced ? 1 : easeOut(clamp((now - v.joined) / T.join))
    let weight = joining, scale = 1
    let opacity = withCapsule ? 1 : clamp((now - v.joined) / (reduced ? T.reducedFade : T.popFade))
    if (!withCapsule && !reduced) scale = 0.4 + 0.6 * easeOutBack(clamp((now - v.joined) / T.pop))
    if (!stays(c, v)) {
      const gone = now - v.left
      if (gone >= (reduced ? T.reducedFade : T.leave)) continue
      weight = Math.min(weight, reduced ? 0 : 1 - easeInOut(clamp(gone / T.leave)))
      const fade = clamp(gone / (reduced ? T.reducedFade : T.leaveFade))
      opacity = Math.min(opacity, 1 - fade)
      if (!reduced) scale = Math.min(scale, 1 - 0.5 * easeIn(fade))
    }
    avatars.push({ user: v.user, x, scale, opacity })
    x += G.step * weight
    total += weight
  }
  const w = G.eyesOnly + G.firstAvatar * Math.min(total, 1) + G.step * Math.max(total - 1, 0)
  let scale = 1, opacity = 1
  if (!reduced) scale = 0.6 + 0.4 * easeOutBack(clamp((now - c.appeared) / T.appear))
  opacity = clamp((now - c.appeared) / (reduced ? T.reducedFade : T.appearFade))
  if (c.vanished != null) {
    const q = clamp((now - c.vanished) / (reduced ? T.reducedFade : T.vanish))
    if (!reduced) scale = Math.min(scale, 1 - 0.4 * easeIn(q))
    opacity = Math.min(opacity, 1 - q)
  }
  const { open, gaze } = eyesAt(c, now, reduced)
  const eyes = G.eyeCenters.map(cx => ({
    cx, cy: G.eyeY,
    whiteWidth: G.whiteWidth, whiteHeight: mix(G.closedHeight, G.whiteHeight, open), whiteOpacity: smoothstep(0, 0.3, open),
    pupilX: cx + gaze * open, pupilWidth: mix(G.closedWidth, G.pupilWidth, open), pupilHeight: mix(G.closedHeight, G.pupilHeight, open)
  }))
  return { width: w, scale, opacity, eyes, avatars }
}

const reducedQuery = typeof window === "undefined" ? null : window.matchMedia?.("(prefers-reduced-motion: reduce)")

// The row's capsule: data-capsule is the timeline's capsule (times in the server's seconds) and
// data-now the server's time when it drew it, so the browser's clock only measures what's passed
// since. Draws a frame per animation frame until it settles, then stops. --wx-here-max (app.css,
// container queries on the row's width) says how many avatars there's room for: drawn again when
// the row's width changes.
export const PresenceCapsule = {
  mounted() {
    this.read()
    this.resized = new ResizeObserver(() => this.run())
    this.resized.observe(this.el.closest(".wx-task") || this.el.parentElement)
    this.onMotion = () => this.run()
    reducedQuery?.addEventListener?.("change", this.onMotion)
    this.run()
  },
  updated() { this.read(); this.run() },
  destroyed() {
    cancelAnimationFrame(this.frame)
    this.resized?.disconnect()
    reducedQuery?.removeEventListener?.("change", this.onMotion)
  },
  read() {
    this.capsule = JSON.parse(this.el.dataset.capsule)
    this.serverNow = Number(this.el.dataset.now)
    this.drawnAt = performance.now()
  },
  run() {
    cancelAnimationFrame(this.frame)
    const tick = () => {
      const now = this.serverNow + (performance.now() - this.drawnAt) / 1000
      const reduced = !!reducedQuery?.matches
      this.draw(frame(this.capsule, now, reduced, this.max()))
      if (now < settlesAt(this.capsule, reduced)) this.frame = requestAnimationFrame(tick)
    }
    tick()
  },
  max() {
    const v = parseInt(getComputedStyle(this.el).getPropertyValue("--wx-here-max"), 10)
    return Number.isNaN(v) ? Infinity : v
  },
  draw(f) {
    const el = this.el
    el.style.width = `${f.width}px`
    el.style.opacity = f.opacity
    el.style.transform = f.scale === 1 ? "" : `scale(${f.scale})`
    el.querySelectorAll(".wx-eye").forEach((g, i) => {
      const e = f.eyes[i]
      const [white, pupil] = g.children
      white.setAttribute("ry", (e.whiteHeight / 2).toFixed(3))
      white.setAttribute("opacity", e.whiteOpacity.toFixed(3))
      pupil.setAttribute("cx", e.pupilX.toFixed(3))
      pupil.setAttribute("rx", (e.pupilWidth / 2).toFixed(3))
      pupil.setAttribute("ry", (e.pupilHeight / 2).toFixed(3))
      // Shut, a line in fg.primary (the pupil's own colour on a light theme, the whites' on a dark one).
      pupil.style.fill = e.whiteOpacity >= 1 ? "" : `color-mix(in srgb, var(--wx-eye-pupil) ${(e.whiteOpacity * 100).toFixed(1)}%, var(--fg-primary))`
    })
    const drawn = new Map(f.avatars.map(a => [a.user, a]))
    el.querySelectorAll(".wx-here-avatar").forEach(a => {
      const d = drawn.get(a.dataset.user)
      a.hidden = !d
      if (!d) return
      a.style.left = `${d.x}px`
      a.style.opacity = d.opacity
      a.style.transform = d.scale === 1 ? "" : `scale(${d.scale})`
    })
  }
}
