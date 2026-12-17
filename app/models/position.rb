class Position < ApplicationRecord
  belongs_to :guard

  def as_event
    {
      id: id,
      guard_id: guard_id,
      observed_at: observed_at.iso8601(3),
      latitude: latitude,
      longitude: longitude
    }
  end
end
