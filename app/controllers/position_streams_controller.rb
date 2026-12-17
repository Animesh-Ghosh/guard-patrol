class PositionStreamsController < ApplicationController
  include ActionController::Live
  include Turbo::Streams::ActionHelper

  MAX_DURATION = 60
  HEARTBEAT_INTERVAL = 10
  CAPACITY = Concurrent::Semaphore.new([ENV.fetch("RAILS_MAX_THREADS", 16).to_i - 4, 1].max)

  def show
    cursor = Integer(request.headers["Last-Event-ID"].presence || params[:after].presence || "0", exception: false)
    return head :bad_request unless cursor&.between?(0, 2**63 - 1)
    return head :service_unavailable unless CAPACITY.try_acquire

    begin
      stream_positions(cursor)
    ensure
      CAPACITY.release
    end
  end

  private

  def stream_positions(cursor)
    response.headers["Content-Type"] = "text/event-stream"
    response.headers["Cache-Control"] = "no-cache, no-store, no-transform"
    response.headers["Last-Modified"] = Time.now.httpdate

    writer = ActionController::Live::SSE.new(response.stream)
    response.stream.write(": connected\n\n")
    started_at = heartbeat_at = monotonic_time

    while monotonic_time - started_at < MAX_DURATION
      positions = PositionFeed.after(cursor)
      positions.each do |position|
        cursor = position.fetch(:id)
        update = turbo_stream_action_tag(:patrol_position, target: "patrol-dashboard",
                                         data: { position: position })
        writer.write(update, id: cursor)
      end

      if monotonic_time - heartbeat_at >= HEARTBEAT_INTERVAL
        response.stream.write(": heartbeat\n\n")
        heartbeat_at = monotonic_time
      end

      sleep PositionFeed::POLL_INTERVAL if positions.size < PositionFeed::BATCH_SIZE
    end
  rescue ActionController::Live::ClientDisconnected, IOError
    # The browser closed the tab or its connection dropped.
  ensure
    response.stream.close
  end

  def monotonic_time
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
