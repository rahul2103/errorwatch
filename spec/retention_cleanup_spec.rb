# frozen_string_literal: true

require "rake"

RSpec.describe "Errorwatch cleanup task" do
  it "removes only occurrences older than retention, including across batches" do
    previous_rake = Rake.application
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    Errorwatch::Engine.load_tasks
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
  ensure
    Rake.application = previous_rake
  end
end
