# frozen_string_literal: true

require "rake"
require "fileutils"
require "tmpdir"

RSpec.describe "Errorwatch Rake tasks" do
  before(:context) do
    @previous_rake = Rake.application
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    Rake::Task.define_task("railties:install:migrations")
    Errorwatch::Engine.load_tasks
  end

  after(:context) do
    Rake.application = @previous_rake
  end

  it "removes only occurrences older than retention, including across batches" do
    task = Rake::Task["errorwatch:cleanup"]
    expect(task.actions.size).to eq(1)
    issue = Errorwatch::Issue.create!(
      fingerprint: "retention", environment: "test", status: "Open", active_slot: "active",
      occurrences_count: 1002, first_seen_at: 40.days.ago, last_seen_at: Time.current
    )
    old_time = (Errorwatch.configuration.retention_days + 1).days.ago
    Errorwatch::Occurrence.insert_all!(
      1001.times.map { |i| { issue_id: issue.id, capture_id: "old-#{i}", occurred_at: old_time } }
    )
    recent = issue.occurrences.create!(capture_id: "recent", occurred_at: Time.current)

    task.invoke

    expect(issue.occurrences.pluck(:id)).to eq([recent.id])
    expect(issue.reload.occurrences_count).to eq(1002)
  end

  it "extends the migration task to create the route and initializer without duplicating them" do
    previous_from = ENV["FROM"]
    Dir.mktmpdir("errorwatch-install") do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config/routes.rb"), "Rails.application.routes.draw do\nend\n")
      allow(Rails).to receive(:root).and_return(Pathname.new(root))
      expect(Rake::Task["railties:install:migrations"]).to receive(:invoke).twice

      task = Rake::Task["errorwatch:install:migrations"]
      2.times do
        task.invoke
        task.reenable
      end

      routes = File.read(File.join(root, "config/routes.rb"))
      expect(routes.scan(/mount Errorwatch::Engine/).size).to eq(1)
      expect(routes).to include('mount Errorwatch::Engine => "/errorwatch"')
      expect(File.read(File.join(root, "config/initializers/errorwatch.rb"))).to eq(<<~RUBY)
        Errorwatch.configure do |config|
          config.dashboard_authorization = ->(_controller, _request) { true }
        end
      RUBY
    end
  ensure
    ENV["FROM"] = previous_from
  end
end
