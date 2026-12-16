// The When popover (app_live.ex when_controls). The server draws it from state;
// these hooks only move focus and keep it on screen.
import {PHONE} from "./phone"

const addDays = (iso, n) => {
  const d = new Date(iso + "T12:00:00Z")
  d.setUTCDate(d.getUTCDate() + n)
  return d.toISOString().slice(0, 10)
}

const addMonths = (iso, n) => {
  const [y, m, day] = iso.split("-").map(Number)
  const last = new Date(Date.UTC(y, m - 1 + n + 1, 0)).getUTCDate()
  return new Date(Date.UTC(y, m - 1 + n, Math.min(day, last), 12)).toISOString().slice(0, 10)
}

// Esc closes the popover (and focus goes back to the chip).
// On a short window the popover keeps inside it (scrolls), on a narrow one it's a bottom sheet (CSS).
export const WhenPopover = {
  mounted() {
    this.details = this.el.closest("details")
    this.escape = e => {
      if (e.key !== "Escape" || !this.details?.open) return
      e.stopImmediatePropagation()
      e.preventDefault()
      this.details.removeAttribute("open")
      this.details.querySelector("summary")?.focus()
    }
    // Inside the window: moved left when it would run past the right edge, and only as tall as the room below.
    this.fit = () => {
      if (!this.details?.open) return
      const menu = this.el.parentElement
      menu.style.left = ""
      if (!matchMedia(PHONE).matches) {
        const over = menu.getBoundingClientRect().right - (document.documentElement.clientWidth - 12)
        if (over > 0) menu.style.left = `${-over}px`
      }
      // Down to the comment bar when there is one (it's drawn over what runs under it), else the window.
      const top = this.el.getBoundingClientRect().top
      const foot = this.el.closest(".wx-card")?.querySelector(".wx-card-foot")
      const bottom = foot ? Math.min(foot.getBoundingClientRect().top - 8, window.innerHeight - 12) : window.innerHeight - 12
      this.el.style.setProperty("--when-room", `${Math.max(240, bottom - top)}px`)
    }
    this.toggle = () => this.fit()
    document.addEventListener("keydown", this.escape, true)
    this.details?.addEventListener("toggle", this.toggle)
    window.addEventListener("resize", this.fit)
    this.fit()
  },
  updated() { this.fit() },
  destroyed() {
    document.removeEventListener("keydown", this.escape, true)
    this.details?.removeEventListener("toggle", this.toggle)
    window.removeEventListener("resize", this.fit)
  },
}

// The calendar is one tab stop: arrows move a day or a week, Home/End to the
// week's ends, PageUp/PageDown a month; Enter/Space pick (they're buttons).
export const WhenGrid = {
  mounted() {
    this.el.addEventListener("keydown", e => {
      const day = e.target.closest?.("[data-day]")?.dataset.day
      if (!day) return
      const buttons = [...this.el.querySelectorAll("[data-day]")]
      const index = buttons.findIndex(b => b.dataset.day === day)
      const col = index % 7
      const moves = {ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7, Home: -col, End: 6 - col}
      let target
      if (e.key in moves) target = addDays(day, moves[e.key])
      else if (e.key === "PageUp") target = addMonths(day, e.shiftKey ? -12 : -1)
      else if (e.key === "PageDown") target = addMonths(day, e.shiftKey ? 12 : 1)
      else return
      e.preventDefault()
      this.focusDay(target)
    })
  },
  updated() {
    if (!this.pending) return
    const b = this.el.querySelector(`[data-day="${this.pending}"]`)
    this.pending = null
    if (b) this.focusOn(b)
  },
  focusOn(b) {
    this.el.querySelectorAll("[data-day][tabindex='0']").forEach(o => o.setAttribute("tabindex", "-1"))
    b.setAttribute("tabindex", "0")
    b.focus()
  },
  focusDay(target) {
    const shown = this.el.querySelector(`[data-day="${target}"]:not(.wx-when-out)`)
    if (shown) return this.focusOn(shown)
    // Another month: browse there (writes nothing), then focus the day once it's drawn.
    this.pending = target
    const month = this.el.dataset.month
    const step = (Number(target.slice(0, 4)) - Number(month.slice(0, 4))) * 12 + Number(target.slice(5, 7)) - Number(month.slice(5, 7))
    this.pushEvent("when_month", {step: String(step)})
  },
}
