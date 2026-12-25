# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"
require "generators/errorwatch/install/install_generator"

RSpec.describe "Errorwatch installation" do
  def write_routes(root, content)
    FileUtils.mkdir_p(File.join(root, "config"))
    File.write(File.join(root, "config/routes.rb"), content)
  end

  def invoke_generator(root)
    Errorwatch::Generators::InstallGenerator.start([], destination_root: root)
  end

  it "preserves an existing initializer and a custom Errorwatch mount" do
    Dir.mktmpdir("errorwatch-install") do |root|
      routes = "Rails.application.routes.draw do\n  mount(Errorwatch::Engine => '/errors')\nend\n"
      write_routes(root, routes)
      initializer = File.join(root, "config/initializers/errorwatch.rb")
      FileUtils.mkdir_p(File.dirname(initializer))
      File.write(initializer, "# existing authorization policy\n")

      invoke_generator(root)

      expect(File.read(initializer)).to eq("# existing authorization policy\n")
      expect(File.read(File.join(root, "config/routes.rb"))).to eq(routes)
    end
  end

  it "reports an unsupported routes file without creating an initializer" do
    Dir.mktmpdir("errorwatch-install") do |root|
      write_routes(root, "# Rails.application.routes.draw do\n# end\n")

      expect { invoke_generator(root) }.to raise_error(RuntimeError, /routes.draw block/)
      expect(File).not_to exist(File.join(root, "config/initializers/errorwatch.rb"))
    end
  end

  it "copies migrations and configures a fresh Rails application" do
    Dir.mktmpdir("errorwatch-host") do |root|
      write_routes(root, "Rails.application.routes.draw do\nend\n")
      File.write(File.join(root, "config/application.rb"), <<~RUBY)
        require "rails/all"
        require "errorwatch"
        class InstallationSpecApp < Rails::Application
          config.root = File.expand_path("..", __dir__)
          config.eager_load = false
          config.secret_key_base = "installation-spec-secret"
          config.hosts.clear
        end
        Rails.application.initialize!
      RUBY
      File.write(File.join(root, "Rakefile"), <<~RUBY)
        require_relative "config/application"
        Rails.application.load_tasks
      RUBY

      env = { "RAILS_ENV" => "test", "DATABASE_URL" => "sqlite3::memory:" }
      output, status = Open3.capture2e(env, RbConfig.ruby, "-S", "bundle", "exec", "rake",
                                      "errorwatch:install:migrations", chdir: root)
      expect(status.success?).to be(true), output
      migration_files = Dir.glob(File.join(root, "db/migrate/*_create_errorwatch_tables*.rb"))
      expect(migration_files.size).to eq(1), output
      routes = File.read(File.join(root, "config/routes.rb"))
      initializer = File.read(File.join(root, "config/initializers/errorwatch.rb"))
      expect(routes).to include('mount Errorwatch::Engine => "/errorwatch"')
      expect(initializer).to include("dashboard_authorization")

      output, status = Open3.capture2e(env, RbConfig.ruby, "-S", "bundle", "exec", "rake",
                                      "errorwatch:install:migrations", chdir: root)
      expect(status.success?).to be(true), output
      expect(Dir.glob(File.join(root, "db/migrate/*_create_errorwatch_tables*.rb"))).to eq(migration_files)
      expect(File.read(File.join(root, "config/routes.rb"))).to eq(routes)
      expect(File.read(File.join(root, "config/initializers/errorwatch.rb"))).to eq(initializer)

      check = <<~RUBY
        abort "authorization not configured" unless Errorwatch.configuration.dashboard_authorization.call(nil, nil) == true
        abort "route not mounted" unless Rails.application.routes.routes.any? { |route| route.path.spec.to_s.include?("/errorwatch") }
      RUBY
      output, status = Open3.capture2e(env, RbConfig.ruby, "-S", "bundle", "exec", "ruby",
                                      "-r", "./config/application", "-e", check, chdir: root)
      expect(status.success?).to be(true), output

      write_routes(root, "# custom routes\n")
      output, status = Open3.capture2e(env, RbConfig.ruby, "-S", "bundle", "exec", "rake",
                                      "errorwatch:install:migrations", chdir: root)
      expect(status.success?).to be(false)
      expect(output).to include("Could not find a routes.draw block")
      expect(File.read(File.join(root, "config/initializers/errorwatch.rb"))).to eq(initializer)
    end
  end
end
