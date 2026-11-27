require "active_record/connection_adapters/postgresql_adapter"

module Minipg
  class Adapter < ActiveRecord::ConnectionAdapters::PostgreSQLAdapter
    # bin/rails dbconsole. The config has no host or port, so let minipg
    # find the server, and start it if needed.
    def self.dbconsole(config, _options = {})
      target = Target.parse(config.database)
      abort "minipg: #{target.path} does not exist. Run bin/rails db:prepare first." unless target.exists?

      command = ["minipg", "shell", target.path]
      command += ["-d", target.dbname] if target.worker?
      Kernel.exec(*command)
    end

    def initialize(...)
      super
      @minipg_target = Target.parse(@config[:database], server: @config[:server])
    end

    private
      def connect
        unless @minipg_target.exists?
          raise ActiveRecord::NoDatabaseError.db_error(@minipg_target.path)
        end

        refresh_connection_parameters
        super
      end

      # PG::Connection#reset reuses the old port. After the server restarts
      # on a new port, that port can belong to another program, so open a
      # new connection instead.
      def reconnect
        old = @connection_parameters
        refresh_connection_parameters if @minipg_target.exists?
        if @connection_parameters != old
          @raw_connection&.finish rescue nil
          @raw_connection = nil
        end
        super
      end

      def refresh_connection_parameters
        @connection_parameters = @connection_parameters.merge(@minipg_target.connection_params)
      end
  end
end
