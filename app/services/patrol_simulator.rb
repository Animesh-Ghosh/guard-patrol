class PatrolSimulator
  INTERVAL = 5
  METERS_PER_SECOND = 1.4
  PARK_LATITUDE = 12.977
  METERS_PER_LATITUDE = 111_195.0
  METERS_PER_LONGITUDE = METERS_PER_LATITUDE * Math.cos(PARK_LATITUDE * Math::PI / 180)

  BEATS = {
    "north" => {
      name: "Asha Rao", beat_name: "North gardens", color: "#008462",
      waypoints: [[12.9790, 77.5942], [12.9793, 77.5950], [12.9789, 77.5957],
                  [12.9784, 77.5954], [12.9785, 77.5946], [12.9790, 77.5942]]
    },
    "west" => {
      name: "Kiran Das", beat_name: "Library loop", color: "#9b5900",
      waypoints: [[12.9759, 77.5919], [12.9765, 77.5922], [12.9767, 77.5929],
                  [12.9759, 77.5932], [12.9754, 77.5927], [12.9759, 77.5919]]
    },
    "east" => {
      name: "Meera Nair", beat_name: "East gardens", color: "#654ac0",
      waypoints: [[12.9760, 77.5961], [12.9765, 77.5971], [12.9772, 77.5972],
                  [12.9774, 77.5965], [12.9768, 77.5959], [12.9760, 77.5961]]
    }
  }.freeze

  def self.seed!
    BEATS.each do |slug, beat|
      Guard.find_or_initialize_by(slug: slug).update!(**beat.except(:waypoints))
    end

    latest_tick = tick_at(Time.current)
    first_missing_tick = Position.maximum(:observed_at)&.to_i
    first_tick = [latest_tick - 120, first_missing_tick.to_i + INTERVAL].max
    first_tick.step(latest_tick, INTERVAL) { |tick| record(at: Time.at(tick)) }
  end

  def self.record(at: Time.current)
    tick = tick_at(at)
    positions = Guard.where(slug: BEATS.keys).order(:id).map do |guard|
      waypoints = BEATS.fetch(guard.slug).fetch(:waypoints)
      latitude, longitude = coordinates_at(waypoints, tick)
      { guard_id: guard.id, observed_at: Time.at(tick).utc, latitude: latitude, longitude: longitude }
    end

    Position.insert_all(positions, unique_by: [:guard_id, :observed_at]) if positions.any?
  end

  def self.tick_at(time)
    time.to_i.div(INTERVAL) * INTERVAL
  end

  def self.coordinates_at(waypoints, tick)
    segments = waypoints.each_cons(2).map do |start, finish|
      length = Math.hypot((finish[0] - start[0]) * METERS_PER_LATITUDE,
                          (finish[1] - start[1]) * METERS_PER_LONGITUDE)
      [start, finish, length]
    end
    remaining = (tick * METERS_PER_SECOND) % segments.sum { |_, _, length| length }

    segments.each do |start, finish, length|
      if remaining < length
        return start.zip(finish).map { |from, to| from + (to - from) * remaining / length }
      end

      remaining -= length
    end

    waypoints.last
  end

  private_class_method :tick_at, :coordinates_at
end
