require "test_helper"

class SimulatePatrolsJobTest < ActiveSupport::TestCase
  test "creates walkable beats and records one position per guard per tick" do
    travel_to Time.utc(2026, 12, 17, 12) do
      PatrolSimulator.seed!
      assert_equal 3, Guard.count
      assert_equal 75, Position.count
      PatrolSimulator.seed!
      assert_equal 75, Position.count

      travel 5.seconds
      assert_difference "Position.count", 3 do
        SimulatePatrolsJob.perform_now
      end
      assert_no_difference "Position.count" do
        SimulatePatrolsJob.perform_now
      end

      Guard.find_each do |guard|
        current, previous = guard.positions.order(observed_at: :desc).limit(2)
        assert_equal 5, current.observed_at - previous.observed_at
        assert_operator Math.hypot(current.latitude - previous.latitude,
                                  current.longitude - previous.longitude), :>, 0
      end
    end
  end
end
