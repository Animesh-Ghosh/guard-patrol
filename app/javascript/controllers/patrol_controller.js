import { Turbo } from "@hotwired/turbo-rails"
import { Controller } from "@hotwired/stimulus"
import { map, tileLayer, polyline, circleMarker, latLngBounds } from "leaflet"

const TRAIL_MS = 15 * 60 * 1000
const STALE_MS = 15 * 1000
const PARK_CENTER = [12.977, 77.595]

export default class extends Controller {
  static targets = ["map", "guard", "status"]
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
      return [Number(row.dataset.guardId), {
        row,
        points: [],
        latest: null,
        trail: polyline([], { color, weight: 4, opacity: 0.85 }).addTo(this.map),
        marker: circleMarker(PARK_CENTER, { radius: 8, color: "#fff", weight: 3, fillColor: color, fillOpacity: 1 })
      }]
    }))

    const snapshot = this.snapshotValue
    this.cursor = snapshot.cursor
    snapshot.positions.forEach((position) => this.record(position))
    snapshot.latest.forEach((position) => this.rememberLatest(position))
    this.refresh()
    this.showAll()
    this.refreshTimer = window.setInterval(() => this.refresh(), 1000)
    this.openStream()
  }

  disconnect() {
    this.close()
  }

  close() {
    window.clearInterval(this.refreshTimer)
    window.clearTimeout(this.reconnectTimer)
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

    source.onopen = () => this.setStatus("live", "Live feed")
    source.onerror = () => {
      this.setStatus("connecting", "Reconnecting")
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

    this.record(position)
    this.cursor = position.id
    this.refresh()
  }

  record(position) {
    const guard = this.guards.get(position.guard_id)
    if (!guard) return

    guard.points.push(position)
    this.rememberLatest(position)
  }

  rememberLatest(position) {
    const guard = this.guards.get(position.guard_id)
    if (guard && (!guard.latest || position.observed_at >= guard.latest.observed_at)) {
      guard.latest = position
    }
  }

  refresh() {
    const now = Date.now()
    this.guards.forEach((guard) => {
      guard.points = guard.points.filter((point) => Date.parse(point.observed_at) >= now - TRAIL_MS)
      guard.points.sort((a, b) => a.observed_at.localeCompare(b.observed_at) || a.id - b.id)
      guard.trail.setLatLngs(guard.points.map((point) => this.coordinates(point)))

      if (guard.latest) {
        guard.marker.setLatLng(this.coordinates(guard.latest)).addTo(this.map)
        const status = guard.row.querySelector("[data-guard-status]")
        const age = Math.max(0, Math.floor((now - Date.parse(guard.latest.observed_at)) / 1000))
        status.textContent = age * 1000 >= STALE_MS ? "Signal stale" : age < 2 ? "Just now" : `${age}s ago`
        status.title = new Date(guard.latest.observed_at).toLocaleString()
        status.dataset.state = age * 1000 >= STALE_MS ? "stale" : "recent"
      }
    })
  }

  focusGuard({ currentTarget }) {
    this.select(currentTarget)
    this.fit([this.guards.get(Number(currentTarget.dataset.guardId))])
  }

  showAll() {
    this.select(null)
    this.fit(this.guards.values())
  }

  fit(guards) {
    const bounds = latLngBounds([])
    for (const guard of guards) {
      for (const point of guard.points) bounds.extend(this.coordinates(point))
      if (guard.latest) bounds.extend(this.coordinates(guard.latest))
    }
    if (bounds.isValid()) this.map.fitBounds(bounds, { padding: [42, 42], maxZoom: 17 })
  }

  select(activeRow) {
    this.guardTargets.forEach((row) => row.setAttribute("aria-pressed", String(row === activeRow)))
  }

  setStatus(state, message) {
    this.statusTarget.dataset.state = state
    this.statusTarget.textContent = message
  }

  coordinates(position) {
    return [position.latitude, position.longitude]
  }
}
