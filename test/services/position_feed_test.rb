require "test_helper"

class PositionFeedTest < ActiveSupport::TestCase
  test "keeps the last known marker for a stale guard and only recent points in trails" do
    guard = Guard.create!(slug: "north", name: "Asha Rao", beat_name: "North gardens", color: "#008462")
    old = guard.positions.create!(observed_at: 20.minutes.ago, latitude: 12.979, longitude: 77.594)

    snapshot = PositionFeed.snapshot([guard])
    assert_equal old.id, snapshot.fetch(:cursor)
    assert_equal [old.id], snapshot.fetch(:latest).pluck(:id)
    assert_empty snapshot.fetch(:positions)

    recent = guard.positions.create!(observed_at: Time.current, latitude: 12.979, longitude: 77.595)

    assert_equal [recent.id], PositionFeed.after(snapshot.fetch(:cursor)).pluck(:id)
    assert_equal [recent.id], PositionFeed.snapshot([guard]).fetch(:positions).pluck(:id)
    assert_empty PositionFeed.after(recent.id)
  end
end
