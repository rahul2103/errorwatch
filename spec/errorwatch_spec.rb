# frozen_string_literal: true

RSpec.describe Errorwatch do
  it "has a version number" do
    expect(Errorwatch::VERSION).not_to be nil
  end

  it "starts with capture enabled and retention set to 30 days" do
    expect(Errorwatch.configuration.capture_enabled).to eq(true)
    expect(Errorwatch.configuration.retention_days).to eq(30)
  end

  it "identifies common operating systems without mistaking Android or ChromeOS for Linux" do
    expect(Errorwatch::Occurrence.client_os("Mozilla/5.0 (Linux; Android 14)")).to eq("Android")
    expect(Errorwatch::Occurrence.client_os("Mozilla/5.0 (X11; CrOS x86_64)")).to eq("ChromeOS")
    expect(Errorwatch::Occurrence.client_os("Example client")).to eq("Unknown")
  end

  it "captures an exception into one issue and occurrence" do
    ActiveJob::Base.queue_adapter = :test
    Errorwatch.capture_exception(StandardError.new("boom"), context: { user_id: 123 })
    Errorwatch::ProcessCaptureJob.perform_now(
      "capture_id" => "capture-1",
      "occurred_at" => Time.current.iso8601,
      "environment" => "test",
      "exception_class" => "StandardError",
      "message" => "boom",
      "backtrace" => "app/services/example.rb:10:in `run'",
      "context" => {}
    )

    expect(Errorwatch::Issue.count).to eq(1)
    expect(Errorwatch::Occurrence.count).to eq(1)
  end

  it "deduplicates worker delivery using capture_id" do
    snapshot = {
      "capture_id" => "capture-duplicate",
      "occurred_at" => Time.current.iso8601,
      "environment" => "test",
      "exception_class" => "StandardError",
      "message" => "boom",
      "backtrace" => "app/services/example.rb:10:in `run'",
      "context" => {}
    }

    Errorwatch::CaptureProcessor.call(snapshot)
    Errorwatch::CaptureProcessor.call(snapshot)

    expect(Errorwatch::Issue.count).to eq(1)
    expect(Errorwatch::Occurrence.count).to eq(1)
    expect(Errorwatch::Issue.first.occurrences_count).to eq(1)
  end

  it "creates a new issue after soft deletion" do
    snapshot = {
      "capture_id" => "capture-before-delete",
      "occurred_at" => Time.current.iso8601,
      "environment" => "test",
      "exception_class" => "StandardError",
      "message" => "boom",
      "backtrace" => "app/services/example.rb:10:in `run'",
      "context" => {}
    }

    Errorwatch::CaptureProcessor.call(snapshot)
    issue = Errorwatch::Issue.first
    issue.update!(deleted_at: Time.current, active_slot: nil)

    snapshot["capture_id"] = "capture-after-delete"
    Errorwatch::CaptureProcessor.call(snapshot)

    expect(Errorwatch::Issue.count).to eq(2)
    expect(Errorwatch::Issue.where(deleted_at: nil).count).to eq(1)
  end

  it "reopens resolved issues but keeps archived issues archived" do
    base = {
      "occurred_at" => Time.current.iso8601,
      "environment" => "test",
      "exception_class" => "StandardError",
      "message" => "boom",
      "backtrace" => "app/services/example.rb:10:in `run'",
      "context" => {}
    }

    base["capture_id"] = "resolved-1"
    Errorwatch::CaptureProcessor.call(base)
    issue = Errorwatch::Issue.first
    issue.update!(status: "Resolved")
    base["capture_id"] = "resolved-2"
    Errorwatch::CaptureProcessor.call(base)
    expect(issue.reload.status).to eq("Open")

    issue.update!(status: "Archived")
    base["capture_id"] = "archived-3"
    Errorwatch::CaptureProcessor.call(base)
    expect(issue.reload.status).to eq("Archived")
  end
end
