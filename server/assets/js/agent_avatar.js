// Agent avatars (app_live.ex avatar/1): an agent is a rounded hexagon in its colour with two
// eyes. Its status shapes only the eyes: queued glances around and blinks (4.6 s loop), working
// swaps two dots (1.38 s). They move only while the agent is at work now (`moves`: working, before
// its live-until, Wx.AgentWork.state); otherwise they're still. WxCore's AgentAvatar, on the same
// 20-unit grid (y down), passing the same cases (fixtures/agent-avatar.json, test/wx_web/agent_avatar_js_test.exs).

const smoothstep = (a, b, x) => {
  const t = Math.min(Math.max((x - a) / (b - a), 0), 1)
  return t * t * (3 - 2 * t)
}
const mod = (a, b) => ((a % b) + b) % b
const mix = (a, b, t) => a + (b - a) * t
const dot = (cx, cy) => ({ cx, cy, halfWidth: 1.3, halfHeight: 1.3, radius: 1.3 })

export const QUEUED_LOOP = 4.6
export const WORKING_LOOP = 1.38

// Still: two upright strokes (queued, or no status), or two dots (working).
export const stillEyes = status =>
  status === "working"
    ? [dot(7.35, 10), dot(12.65, 10)]
    : [7.35, 12.65].map(cx => ({ cx, cy: 9.55, halfWidth: 0.95, halfHeight: 1.9, radius: 0.95 }))

const glance = t => {
  const seconds = mod(t + 0.62, QUEUED_LOOP)
  const phase = (seconds * 2 * Math.PI) / QUEUED_LOOP
  const look = Math.sin(phase + 0.24 * Math.sin(2 * phase - 0.4))
  const lift = 0.88 * Math.sin(2 * phase - 0.58) + 0.38 * Math.cos(phase + 0.4)
  const blink = smoothstep(2.05, 2.135, seconds) * (1 - smoothstep(2.135, 2.265, seconds))
  const radius = mix(0.98, 0.57, blink)
  return [-1, 1].map(side => {
    const interest = side * look
    const halfHeight = (0.95 + 0.23 * interest + 0.12 * lift) * (1 - blink)
    return {
      cx: 10 + 1.95 * look + side * 2.65,
      cy: 20 - (10.35 + lift + 0.25 * interest),
      halfWidth: 0.62 * blink + radius,
      halfHeight: halfHeight + radius,
      radius
    }
  })
}

const swap = t => {
  const seconds = mod(t + 0.49, WORKING_LOOP)
  const angle = Math.PI * smoothstep(0, 0.87, seconds)
  const x = -2.65 * Math.cos(angle), y = 3.35 * Math.sin(angle)
  return [dot(10 + x, 10 - y), dot(10 - x, 10 + y)]
}

// The two eyes t seconds in ("queued", "working" or null), phase (0..1) of a loop further on.
export const eyes = (status, t, reducedMotion, phase = 0) => {
  if (!status || reducedMotion) return stillEyes(status)
  return status === "working" ? swap(t + phase * WORKING_LOOP) : glance(t + phase * QUEUED_LOOP)
}

// Whether the eyes move at `now` (ms): working, before liveUntil (ms; null: still), motion not
// reduced. WxCore's AgentAvatar.moves.
export const moves = (status, liveUntil, now, reducedMotion) =>
  status === "working" && liveUntil != null && now < liveUntil && !reducedMotion

// FNV-1a, 64 bits, over the UTF-8 bytes: WxCore's StableHash.fnv1a.
const fnv1a = s => {
  let hash = 0xcbf29ce484222325n
  for (const byte of new TextEncoder().encode(s)) hash = ((hash ^ BigInt(byte)) * 0x100000001b3n) & 0xffffffffffffffffn
  return hash
}

// Where in its loop an avatar's eyes are (0..1), from the agent and the to-do it's on (the
// agent alone without one): out of step with its neighbours, the same on every redraw and
// device. WxCore's AgentAvatar.phase (fixtures/agent-avatar.json's "phases").
export const phase = (agent, task) => Number(fnv1a(task ? `${agent} ${task}` : agent) % 1000000n) / 1000000

const reduced = typeof window === "undefined" ? null : window.matchMedia?.("(prefers-reduced-motion: reduce)")

const liveUntilOf = el => (el.dataset.liveUntil ? Number(el.dataset.liveUntil) : null)

// The row's agent avatar: draws its eyes from the elapsed time while it's on screen
// (IntersectionObserver) and the agent is at work now (data-live-until, ms; it stops then),
// still otherwise and with reduced motion. The status is the element's data-status, from the
// server; a change is said once (the polite region #wx-agent-said).
export const AgentAvatar = {
  mounted() {
    this.rects = this.el.querySelectorAll(".wx-agent-eye")
    this.status = this.el.dataset.status || null
    this.liveUntil = liveUntilOf(this.el)
    this.phase = phase(this.el.dataset.agent || "", this.el.dataset.task || null)
    this.visible = false
    this.observer = new IntersectionObserver(entries => {
      this.visible = entries.some(e => e.isIntersecting)
      this.run()
    })
    this.observer.observe(this.el)
    this.onMotion = () => this.run()
    reduced?.addEventListener?.("change", this.onMotion)
    this.run()
  },
  updated() {
    this.rects = this.el.querySelectorAll(".wx-agent-eye")
    this.phase = phase(this.el.dataset.agent || "", this.el.dataset.task || null)
    this.liveUntil = liveUntilOf(this.el)
    const status = this.el.dataset.status || null
    if (status !== this.status) {
      this.status = status
      if (this.el.dataset.quiet) return this.run()
      const said = document.getElementById("wx-agent-said")
      if (said) said.textContent = this.el.getAttribute("aria-label") || ""
    }
    this.run()
  },
  destroyed() {
    this.observer?.disconnect()
    reduced?.removeEventListener?.("change", this.onMotion)
    cancelAnimationFrame(this.frame)
    clearTimeout(this.stop)
  },
  draw(t, still) {
    eyes(this.status, t, still, this.phase).forEach((e, i) => {
      const r = this.rects[i]
      if (!r) return
      r.setAttribute("x", (e.cx - e.halfWidth).toFixed(3))
      r.setAttribute("y", (e.cy - e.halfHeight).toFixed(3))
      r.setAttribute("width", (e.halfWidth * 2).toFixed(3))
      r.setAttribute("height", (e.halfHeight * 2).toFixed(3))
      r.setAttribute("rx", e.radius.toFixed(3))
    })
  },
  run() {
    cancelAnimationFrame(this.frame)
    clearTimeout(this.stop)
    this.frame = null
    const now = Date.now()
    const moving = this.visible && moves(this.status, this.liveUntil, now, reduced?.matches)
    if (!moving) return this.draw(0, true)
    // Its window over, the eyes stop (run again finds it isn't live).
    this.stop = setTimeout(() => this.run(), this.liveUntil - now)
    // Restarts from its first frame each time it's back on screen.
    const start = performance.now()
    const tick = now => {
      this.draw((now - start) / 1000, false)
      this.frame = requestAnimationFrame(tick)
    }
    this.frame = requestAnimationFrame(tick)
  }
}
