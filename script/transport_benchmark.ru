require_relative "../config/environment"

abort "Run the transport benchmark in development only" unless Rails.env.development?
Rails.logger.level = Logger::WARN

if ENV["BENCHMARK_TRANSPORT"] == "cable"
  class PatrolBenchmarkChannel < ActionCable::Channel::Base
    def subscribed
      stream_from "patrol_benchmark"
    end
  end

  cable = ActionCable.server
  cable.config.disable_request_forgery_protection = true
  Thread.new do
    cursor = Rails.application.executor.wrap { Position.maximum(:id).to_i }
    loop do
      Rails.application.executor.wrap do
        PositionFeed.after(cursor).each do |position|
          Turbo::StreamsChannel.broadcast_action_to("patrol_benchmark", action: :patrol_position,
            target: "patrol-dashboard", attributes: { data: { position: position } }, render: false)
          cursor = position.fetch(:id)
        end
      end
      sleep PositionFeed::POLL_INTERVAL
    end
  end

  map("/cable") { run cable }
end

map("/") { run Rails.application }
