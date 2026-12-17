class SimulatePatrolsJob < ApplicationJob
  queue_as :default

  def perform
    PatrolSimulator.record(at: enqueued_at || Time.current)
  end
end
