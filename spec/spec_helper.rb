# frozen_string_literal: true

require "simplecov"
SimpleCov.start do
  add_filter "/spec/"
  add_filter "/lib/errorwatch/version.rb"
end

require "rails"
require "errorwatch"
require "active_record"
require "active_job"

ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
ActiveRecord::Migration.verbose = false
require_relative "../db/migrate/20261225000001_create_errorwatch_tables"
CreateErrorwatchTables.new.change

require_relative "../app/models/errorwatch/issue"
require_relative "../app/models/errorwatch/occurrence"
require_relative "../app/jobs/errorwatch/process_capture_job"

ActiveJob::Base.queue_adapter = :test

RSpec.configure do |config|
  config.around do |example|
    ActiveRecord::Base.connection.transaction(joinable: false) do
      example.run
      raise ActiveRecord::Rollback
    end
  end
end

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = ".rspec_status"

  # Disable RSpec exposing methods globally on `Module` and `main`
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end
end
