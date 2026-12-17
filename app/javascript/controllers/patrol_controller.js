import { Turbo } from "@hotwired/turbo-rails"
import { Controller } from "@hotwired/stimulus"
import { map, tileLayer, polyline, marker, divIcon, latLngBounds } from "leaflet"

const TRAIL_MS = 15 * 60 * 1000
const STALE_MS = 15 * 1000
const PARK_CENTER = [12.977, 77.595]
const clockTime = new Intl.DateTimeFormat(undefined, { timeStyle: "medium" })
const datedTime = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" })

export default class extends Controller {
  static targets = ["map", "guard", "connection", "pulse", "summary", "focus", "mapHeading", "fitButton"]
  static values = { streamUrl: String, snapshot: Object }

  connect() {
    this.map = map(this.mapTarget).setView(PARK_CENTER, 16)
    const tiles = tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
    })
    tiles.addTo(this.map)

    this.guards = new Map(this.guardTargets.map((row) => {
      const color = row.dataset.color
      const label = row.querySelector(".guard-initials").cloneNode(true)
      label.style.setProperty("--beat-color", color)
      const icon = divIcon({ className: "map-marker", html: label, iconSize: [30, 30] })
      return [Number(row.dataset.guardId), {
        row,
        name: row.dataset.guardName,
        label,
        points: [],
        latest: null,
        trailDirty: false,
        status: row.querySelector("[data-guard-status]"),
        fixState: row.querySelector("[data-fix-state]"),
        fixTime: row.querySelector("[data-fix-time]"),
        trail: polyline([], { color, weight: 4, opacity: 0.85 }).addTo(this.map),
        marker: marker(PARK_CENTER, { icon, interactive: false, keyboard: false })
      }]
    }))

    const snapshot = this.snapshotValue
    this.cursor = snapshot.cursor
    snapshot.positions.forEach((position) => this.record(position))
    snapshot.latest.forEach((position) => this.rememberLatest(this.guards.get(position.guard_id), position))
    this.refresh()
    this.showAll()
    this.map.on("moveend", () => this.updateFitButton())

    this.refreshTimer = window.setInterval(() => this.refresh(), 1000)
    this.openStream()
  }

  disconnect() {
    this.close()
  }

  close() {
    window.clearInterval(this.refreshTimer)
    window.clearTimeout(this.reconnectTimer)
    window.cancelAnimationFrame(this.refreshFrame)
    this.refreshFrame = null
    this.pulse?.cancel()
    this.closeStream()
    this.map?.remove()
    this.map = null
  }

  openStream() {
    const url = new URL(this.streamUrlValue, window.location.origin)
    url.searchParams.set("after", this.cursor)
    const source = new EventSource(url)
    this.source = source
    Turbo.connectStreamSource(source)

    source.onopen = () => this.setConnection("connected", "Feed connected")
    source.onerror = () => {
      this.setConnection("connecting", "Reconnecting feed")
      this.pulse?.cancel()
      this.closeStream()
      this.reconnectTimer = window.setTimeout(() => this.openStream(), 1500)
    }
  }

  closeStream() {
    if (!this.source) return

    Turbo.disconnectStreamSource(this.source)
    this.source.close()
    this.source = null
  }

  receivePosition({ detail: position }) {
    if (position.id <= this.cursor) return

    this.cursor = position.id
    const isLatest = this.record(position)
    if (isLatest && Date.now() - Date.parse(position.observed_at) < STALE_MS) this.pulseOnFix()
    this.refreshFrame ??= window.requestAnimationFrame(() => {
      this.refreshFrame = null
      this.refresh()
    })
  }

  record(position) {
    const guard = this.guards.get(position.guard_id)
    if (!guard) return false

    guard.points.push(position)
    guard.trailDirty = true
    return this.rememberLatest(guard, position)
  }

  rememberLatest(guard, position) {
    if (!guard || (guard.latest && position.observed_at <= guard.latest.observed_at)) return false

    guard.latest = position
    guard.marker.setLatLng(this.coordinates(position)).addTo(this.map)
    return true
  }

  refresh() {
    const now = Date.now()
    let stale = 0
    let reporting = 0

    this.guards.forEach((guard) => {
      const points = guard.points.filter((point) => Date.parse(point.observed_at) >= now - TRAIL_MS)
      if (guard.trailDirty || points.length !== guard.points.length) {
        points.sort((a, b) => a.observed_at.localeCompare(b.observed_at) || a.id - b.id)
        guard.points = points
        guard.trail.setLatLngs(points.map((point) => this.coordinates(point)))
        guard.trailDirty = false
      }
      if (!guard.latest) return

      const age = Math.max(0, now - Date.parse(guard.latest.observed_at))
      if (age >= STALE_MS) stale += 1
      else reporting += 1

      this.updateGuardStatus(guard, age, now)
    })

    this.updateSummary(reporting, stale)
    this.updateFitButton()
  }

  updateGuardStatus(guard, age, now) {
    const isStale = age >= STALE_MS
    const seconds = Math.floor(age / 5000) * 5
    const label = isStale ? "Stale" : seconds === 0 ? "Just now" : `${seconds}s ago`
    guard.status.dataset.state = isStale ? "stale" : "recent"
    guard.label.classList.toggle("is-stale", isStale)
    if (guard.fixState.textContent !== label) guard.fixState.textContent = label
    guard.fixTime.hidden = !isStale

    if (isStale) {
      const observed = new Date(guard.latest.observed_at)
      const formatter = observed.toDateString() === new Date(now).toDateString() ? clockTime : datedTime
      const lastSeen = `Last seen ${formatter.format(observed)}`
      guard.fixTime.dateTime = guard.latest.observed_at
      if (guard.fixTime.textContent !== lastSeen) guard.fixTime.textContent = lastSeen
    }
  }

  updateSummary(reporting, stale) {
    const waiting = this.guards.size - reporting - stale
    const signature = `${reporting}/${stale}/${waiting}`
    if (this.summaryTarget.dataset.counts === signature) return

    const counts = [{ text: `${reporting} reporting`, state: "reporting" }]
    if (stale) counts.push({ text: `${stale} stale`, state: "stale" })
    if (waiting) counts.push({ text: `${waiting} awaiting fix`, state: "waiting" })
    if (!this.guards.size) counts[0].text = "No guards"

    this.summaryTarget.replaceChildren(...counts.map(({ text, state }) => {
      const count = document.createElement("span")
      count.dataset.state = state
      count.textContent = text
      return count
    }))
    this.summaryTarget.dataset.counts = signature
  }

  pulseOnFix() {
    if (this.pulse?.playState === "running" || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return

    this.pulse = this.pulseTarget.animate([
      { boxShadow: "0 0 0 0 #16754d95" },
      { boxShadow: "0 0 0 7px #16754d00" }
    ], { duration: 700, easing: "ease-out" })
  }

  focusGuard({ currentTarget }) {
    const selected = this.guards.get(Number(currentTarget.dataset.guardId))
    this.select(selected)
    this.fit([selected])
    this.updateFitButton()

    if (window.matchMedia("(max-width: 760px)").matches && this.mapHeadingTarget.getBoundingClientRect().top < 0) {
      this.mapHeadingTarget.focus({ preventScroll: true })
      this.mapHeadingTarget.scrollIntoView({ block: "start" })
    }
  }

  showAll() {
    this.select(null)
    this.fit(this.guards.values())
    this.overview = { center: this.map.getCenter(), zoom: this.map.getZoom() }
    this.updateFitButton()
  }

  fit(guards) {
    const bounds = latLngBounds([])
    for (const guard of guards) {
      for (const point of guard.points) bounds.extend(this.coordinates(point))
      if (guard.latest) bounds.extend(this.coordinates(guard.latest))
    }
    if (bounds.isValid()) this.map.fitBounds(bounds, { padding: [42, 42], maxZoom: 17, animate: false })
    else this.map.setView(PARK_CENTER, 16, { animate: false })
  }

  select(selected) {
    this.selected = selected
    this.focusTarget.textContent = selected ? `Focused on ${selected.name}` : "All guards"

    this.guards.forEach((guard) => {
      const active = guard === selected
      guard.row.setAttribute("aria-pressed", String(active))
      guard.label.classList.toggle("is-focused", active)
      guard.marker.setZIndexOffset(active ? 1000 : 0)
      guard.trail.setStyle({ weight: active ? 6 : 4, opacity: selected && !active ? 0.35 : 0.85 })
    })
  }

  updateFitButton() {
    if (!this.overview) return

    const atOverview = this.overview.zoom === this.map.getZoom() && this.overview.center.equals(this.map.getCenter())
    const bounds = this.map.getBounds()
    const positionOutsideView = [...this.guards.values()].some((guard) =>
      guard.latest && !bounds.contains(this.coordinates(guard.latest))
    )
    this.fitButtonTarget.disabled = !this.selected && atOverview && !positionOutsideView
  }

  setConnection(state, message) {
    this.connectionTarget.parentElement.dataset.state = state
    this.connectionTarget.textContent = message
  }

  coordinates(position) {
    return [position.latitude, position.longitude]
  }
}
