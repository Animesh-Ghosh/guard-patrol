import { Turbo } from "@hotwired/turbo-rails"
import "controllers"

Turbo.StreamActions.patrol_position = function () {
  const position = JSON.parse(this.dataset.position)
  this.targetElements.forEach((element) => {
    element.dispatchEvent(new CustomEvent("patrol:position", { detail: position }))
  })
}
