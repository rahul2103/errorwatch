# frozen_string_literal: true

require "simplecov"

class CoverageByFileFormatter
  def format(result)
    puts "\nRuby line coverage by file:"
    result.files.sort_by(&:filename).each do |file|
      path = file.filename.delete_prefix("#{SimpleCov.root}/")
      puts Kernel.format("%6.2f%% (%3d/%-3d) %s", file.covered_percent, file.covered_lines.size, file.lines_of_code, path)
    end
  end
end

SimpleCov.formatters = [SimpleCov::Formatter::HTMLFormatter, CoverageByFileFormatter]
SimpleCov.start do
  add_filter "/spec/"
  track_files "{app,lib,config,db}/**/*.{rb,rake}"
end

ENV["RAILS_ENV"] = "test"
ENV["DATABASE_URL"] = "sqlite3::memory:"
require "rails/all"
require "errorwatch"

class ErrorwatchSpecApp < Rails::Application
  config.root = File.expand_path("..", __dir__)
  config.eager_load = false
  config.secret_key_base = "errorwatch-test-secret-key-base"
  config.hosts.clear
  config.action_dispatch.show_exceptions = :rescuable
  config.active_job.queue_adapter = :test
  config.action_mailer.delivery_method = :test
  config.logger = Logger.new(File::NULL)
  config.paths["config/routes.rb"] = []
end

ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
ErrorwatchSpecApp.initialize!
ErrorwatchSpecApp.routes.draw { mount Errorwatch::Engine => "/errorwatch" }
Errorwatch.configure { |config| config.dashboard_authorization = ->(_controller, _request) { true } }

require "rspec/rails"
ActiveRecord::Migration.verbose = false
require_relative "../db/migrate/20261225000001_create_errorwatch_tables"
CreateErrorwatchTables.new.change

ActiveJob::Base.queue_adapter = :test

RSpec.configure do |config|
  config.include ActiveJob::TestHelper
  config.use_transactional_fixtures = false

  config.before do
    clear_enqueued_jobs
    clear_performed_jobs
  end

  config.around do |example|
    ActiveRecord::Base.connection.transaction(joinable: false) do
      example.run
      raise ActiveRecord::Rollback
    end
  end

  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = ".rspec_status"

  # Disable RSpec exposing methods globally on `Module` and `main`
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end
end
