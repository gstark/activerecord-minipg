require "fileutils"

module Minipg
  # db:create and db:drop make and delete the .pgdb directory. Parallel
  # test workers get a database inside the cluster instead. All other tasks
  # go to the PostgreSQL tasks with the real host, port and credentials.
  class DatabaseTasks < ActiveRecord::Tasks::AbstractTasks
    def initialize(db_config)
      super
      @target = Target.parse(db_config.database, server: db_config.configuration_hash[:server])
    end

    def create
      if @target.worker?
        @target.init unless @target.exists?
        postgresql.create
      elsif @target.exists?
        raise ActiveRecord::DatabaseAlreadyExists
      else
        @target.init
      end
    end

    def drop
      if @target.worker?
        postgresql.drop if @target.exists?
      elsif @target.exists?
        @target.stop
        FileUtils.rm_rf(@target.path)
      end
    end

    def purge
      postgresql.purge
    end

    def structure_dump(...)
      postgresql.structure_dump(...)
    end

    def structure_load(...)
      postgresql.structure_load(...)
    end

    private
      def postgresql
        params = @target.connection_params
        config = db_config.configuration_hash.merge(
          adapter: "postgresql",
          host: params[:host],
          port: params[:port],
          username: params[:user],
          password: params[:password],
          database: params[:dbname]
        )
        resolved = ActiveRecord::DatabaseConfigurations::HashConfig.new(db_config.env_name, db_config.name, config)
        ActiveRecord::Tasks::PostgreSQLDatabaseTasks.new(resolved)
      end
  end
end
