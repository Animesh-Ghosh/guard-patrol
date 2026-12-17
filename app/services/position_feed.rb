class PositionFeed
  TRAIL_DURATION = 15.minutes
  POLL_INTERVAL = 0.5
  BATCH_SIZE = 250

  def self.snapshot(guards)
    Position.transaction do
      {
        cursor: Position.maximum(:id).to_i,
        latest: guards.filter_map { |guard| guard.positions.order(observed_at: :desc).first&.as_event },
        positions: Position.where(observed_at: TRAIL_DURATION.ago..).order(:observed_at, :id).map(&:as_event)
      }
    end
  end

  def self.after(cursor)
    # Each read gets a fresh view of commits from the queue process.
    Position.connection_pool.with_connection(prevent_permanent_checkout: true) do
      Position.uncached do
        Position.where("id > ?", cursor).where(observed_at: TRAIL_DURATION.ago..)
                .order(:id).limit(BATCH_SIZE).map(&:as_event)
      end
    end
  end
end
