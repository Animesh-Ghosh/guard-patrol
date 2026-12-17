require "bundler/setup"
require "cgi"
require "json"
require "net/http"
require "socket"
require "sqlite3"
require "time"
require "timeout"
require "tmpdir"
require "websocket/driver"

HOST = "127.0.0.1"
PORT = Integer(ENV.fetch("BENCHMARK_PORT", 3043))
TICKS = 10
TICK_INTERVAL = 0.75

class Subscriber
  attr_reader :received

  def initialize(transport, cursor, ready)
    @received = {}
    @thread = Thread.new do
      if transport == "sse"
        read_sse(cursor, ready)
      else
        read_cable(ready)
      end
    end
    @thread.report_on_exception = false
  end

  def stop
    @thread.kill.join
  end

  private

  def record(turbo_stream)
    position = JSON.parse(CGI.unescapeHTML(turbo_stream[/data-position="([^"]+)"/, 1]))
    @received[position.fetch("id")] ||= Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def read_sse(cursor, ready)
    Net::HTTP.start(HOST, PORT, nil) do |http|
      http.request_get("/positions/stream?after=#{cursor}") do |response|
        raise "SSE returned #{response.code}" unless response.is_a?(Net::HTTPOK)

        ready << true
        buffer = +""
        response.read_body do |chunk|
          buffer << chunk
          while (newline = buffer.index("\n"))
            line = buffer.slice!(0..newline)
            record(line.delete_prefix("data: ")) if line.start_with?("data: ")
          end
        end
      end
    end
  end

  CableSocket = Struct.new(:url, :socket) do
    def write(data)
      socket.write(data)
    end
  end

  def read_cable(ready)
    TCPSocket.open(HOST, PORT) do |socket|
      driver = WebSocket::Driver.client(CableSocket.new("ws://#{HOST}:#{PORT}/cable", socket),
                                         protocols: ["actioncable-v1-json"])
      identifier = JSON.generate(channel: "PatrolBenchmarkChannel")
      driver.on(:message) do |event|
        response = JSON.parse(event.data)
        case response["type"]
        when "welcome"
          driver.text(JSON.generate(command: "subscribe", identifier: identifier))
        when "confirm_subscription"
          ready << true
        when nil
          record(response.fetch("message"))
        end
      end
      driver.start
      loop { driver.parse(socket.readpartial(4096)) }
    end
  end
end

def verify_http(path)
  response = Net::HTTP.start(HOST, PORT, nil, open_timeout: 1, read_timeout: 2) do |http|
    http.get(path)
  end
  raise "GET #{path} returned #{response.code}" unless response.is_a?(Net::HTTPOK)
end

def wait_for_server
  Timeout.timeout(12) do
    loop do
      begin
        return verify_http("/up")
      rescue Errno::ECONNREFUSED, Errno::ECONNRESET
        sleep 0.1
      end
    end
  end
end

def percentile(values, fraction)
  sorted = values.sort
  sorted.fetch((sorted.size * fraction).ceil - 1, Float::NAN)
end

def process_stats(pid)
  cpu, rss = IO.popen(["ps", "-o", "%cpu=,rss=", "-p", pid.to_s], &:read).split.map(&:to_f)
  thread_lines = IO.popen(["ps", "-M", "-p", pid.to_s], &:read).lines
  [cpu, rss / 1024, thread_lines.length - 1]
end

def measure(transport, count, db, directory)
  env = {
    "RAILS_ENV" => "development",
    "RAILS_MAX_THREADS" => "64",
    "SQLITE_STORAGE_PATH" => directory,
    "BENCHMARK_TRANSPORT" => transport
  }
  log = File.join(directory, "puma.log")
  pid = Process.spawn(env, "bundle", "exec", "puma", "-b", "tcp://#{HOST}:#{PORT}",
                      "script/transport_benchmark.ru", out: log, err: [:child, :out])
  subscribers = []
  wait_for_server
  cursor = db.get_first_value("SELECT MAX(id) FROM positions")
  guards = db.execute("SELECT id FROM guards ORDER BY id").flatten
  ready = Queue.new
  subscribers = Array.new(count) { Subscriber.new(transport, cursor, ready) }
  Timeout.timeout(15) { count.times { ready.pop } }

  commits = {}
  metrics = []
  dashboard_ms = []
  TICKS.times do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    observed_at = Time.now.utc.strftime("%Y-%m-%d %H:%M:%S.%6N")
    ids = db.transaction do
      guards.map do |guard_id|
        db.execute("INSERT INTO positions (guard_id, observed_at, latitude, longitude) VALUES (?, ?, ?, ?)",
                   [guard_id, observed_at, 12.977, 77.595])
        db.last_insert_row_id
      end
    end
    committed_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ids.each { |id| commits[id] = committed_at }

    verify_http("/")
    dashboard_ms << (Process.clock_gettime(Process::CLOCK_MONOTONIC) - committed_at) * 1000
    metrics << process_stats(pid)
    remaining = TICK_INTERVAL - (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
    sleep remaining if remaining.positive?
  end
  sleep 1

  delays = subscribers.flat_map do |subscriber|
    commits.filter_map do |id, committed_at|
      received_at = subscriber.received[id]
      (received_at - committed_at) * 1000 if received_at
    end
  end
  cpu, rss, threads = metrics.transpose
  printf "%-5s %3d %8.1f %8.1f %7.1f %8.1f %7d %7d %10.1f\n",
         transport, count, percentile(delays, 0.5), percentile(delays, 0.95), cpu.sum / cpu.size,
         rss.max, threads.max, count * commits.size - delays.size, percentile(dashboard_ms, 0.95)
rescue StandardError
  warn File.read(log) if File.exist?(log)
  raise
ensure
  subscribers&.each(&:stop)
  if pid
    Process.kill("TERM", pid)
    begin
      Timeout.timeout(3) { Process.wait(pid) }
    rescue Timeout::Error
      Process.kill("KILL", pid)
      Process.wait(pid)
    end
  end
end

Dir.mktmpdir("guard-patrol-bench") do |directory|
  env = { "SQLITE_STORAGE_PATH" => directory, "RAILS_ENV" => "development" }
  abort "Failed to initialize benchmark databases" unless system(env, "bin/rails", "db:prepare")
  SQLite3::Database.new(File.join(directory, "development.sqlite3")) do |db|
    db.busy_timeout = 5000
    puts "Mode    N   p50 ms   p95 ms   CPU %  RSS MiB Threads  Missed  Page p95"
    [1, 10, 50].each do |count|
      %w[sse cable].each { |mode| measure(mode, count, db, directory) }
    end
  end
end
