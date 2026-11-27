require "open3"
require "uri"
require "pg"
require "active_record"

module Minipg
  # A `database:` value from database.yml. The value is a path to a .pgdb
  # directory. Parallel test workers add "_<n>" to it, and that maps to a
  # second database in the same cluster.
  #
  # The `server:` value from database.yml selects who stops the server:
  # - "shared" (default): minipg's background server. It stops by itself
  #   after MINIPG_IDLE seconds without clients.
  # - "owned": this process starts the server and stops it at exit.
  class Target
    SERVER_MODES = %w[shared owned].freeze

    attr_reader :path, :suffix

    def self.parse(database, server: nil)
      server = (server || "shared").to_s
      unless SERVER_MODES.include?(server)
        raise ArgumentError, "minipg: server must be one of #{SERVER_MODES.join(", ")}, not #{server.inspect}"
      end

      match = database.to_s.match(/\A(?<path>.+\.pgdb)(?<suffix>_\d+)?\z/)
      unless match
        raise ArgumentError, "minipg: database must be a path that ends in .pgdb, not #{database.inspect}"
      end

      new(File.expand_path(match[:path], root), match[:suffix].to_s, server)
    end

    def self.root
      defined?(::Rails.root) && ::Rails.root ? ::Rails.root.to_s : Dir.pwd
    end

    def initialize(path, suffix, server)
      @path = path
      @suffix = suffix
      @server = server
    end

    def exists?
      File.exist?(File.join(path, "minipg.toml"))
    end

    def worker?
      !suffix.empty?
    end

    def running?
      _, status = Open3.capture2e("minipg", "status", path)
      status.success?
    end

    def owned?
      @server == "owned"
    end

    def start
      return if running?

      if owned?
        OwnedServers.start(self)
      else
        # Any minipg command starts a background server on demand.
        run!("minipg", path, "select 1")
      end
    end

    def init
      run!("minipg", "init", path)
    end

    def stop
      run!("minipg", "stop", path)
    end

    # Connection parameters for the PG gem. The port can change when the
    # server restarts, so read them again for each connection.
    def connection_params
      start
      uri = URI.parse(url)
      {
        host: uri.host,
        port: uri.port,
        user: URI.decode_www_form_component(uri.user),
        password: URI.decode_www_form_component(uri.password),
        dbname: dbname(uri)
      }
    end

    def url
      run!("minipg", "url", path).strip
    end

    # `minipg status` succeeds as soon as a server holds the lock, which is
    # about 2s before Postgres accepts connections.
    def ready?
      running? && PG::Connection.ping(url) == PG::PQPING_OK
    end

    def dbname(uri = URI.parse(url))
      uri.path.delete_prefix("/") + suffix
    end

    private
      def run!(*command)
        output, status = Open3.capture2e(*command)
        raise ActiveRecord::ConnectionNotEstablished, "#{command.join(" ")} failed: #{output.strip}" unless status.success?

        output
      end
  end

  # Servers that `server: owned` started. Only the process that started a
  # server stops it, because forked children (Puma workers, parallel test
  # workers) run the same at_exit hooks.
  module OwnedServers
    START_TIMEOUT = 60
    # A safety net: if this process dies without its at_exit hooks, the
    # server still stops after this many seconds without clients.
    IDLE_SECONDS = 60

    @servers = {} # path => [server pid, owner pid]
    @lock = Mutex.new

    def self.start(target)
      @lock.synchronize do
        return if target.running?

        pid = Process.spawn("minipg", "serve", target.path, "--idle", IDLE_SECONDS.to_s,
          in: File::NULL, out: File::NULL, err: File::NULL, pgroup: true)
        @servers[target.path] = [pid, Process.pid]
        wait_until_ready(target, pid)
      end
    end

    def self.stop_all
      mine = @servers.select { |_, (_, owner)| owner == Process.pid }
      mine.each_value do |(pid, _)|
        Process.kill("TERM", pid)
      rescue Errno::ESRCH
      end
      mine.each do |path, (pid, _)|
        Process.wait(pid)
      rescue Errno::ECHILD
      ensure
        @servers.delete(path)
      end
    end

    def self.wait_until_ready(target, pid)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + START_TIMEOUT
      exited = false
      until target.ready?
        if !exited && Process.wait(pid, Process::WNOHANG)
          exited = true
          @servers.delete(target.path)
          # Another process can start the server first. Then serve exits,
          # and this process waits for the other server.
          unless target.running?
            raise ActiveRecord::ConnectionNotEstablished, "minipg serve #{target.path} exited. Run `minipg logs #{target.path}` for details."
          end
        end
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
          raise ActiveRecord::ConnectionNotEstablished, "minipg serve #{target.path} did not start in #{START_TIMEOUT}s"
        end

        sleep 0.05
      end
    end
    private_class_method :wait_until_ready

    at_exit { stop_all }
  end
end

ActiveRecord::ConnectionAdapters.register("minipg", "Minipg::Adapter", "minipg/adapter")
ActiveRecord::Tasks::DatabaseTasks.register_task(/minipg/, "Minipg::DatabaseTasks")
require "minipg/database_tasks"
