# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Errorwatch dashboard", type: :request do
  include ActiveJob::TestHelper

  it "mounts the dashboard in the test environment" do
    get "/errorwatch/"

    expect(response).to have_http_status(:success)
    expect(response.body).to include("ew-app")
    expect(response.body).to include("errorwatch/dashboard")
    expect(response.body).not_to match(/Overview|Errorwatch is running locally|7 Days|This Month/)
    expect(response.body).to include("fonts.googleapis.com/css2?family=Inter")
    assert_select "details.ew-advanced-filter:not([open])" do
      assert_select "summary[aria-label='Advanced filters']"
      assert_select "input[name='q[environment_eq]']"
      assert_select "select[name='q[status_eq]']"
      assert_select ".ew-filter-count", count: 0
    end
  end

  it "filters issues by occurrence details and status on the dashboard and poll" do
    matching = Errorwatch::Issue.create!(
      fingerprint: "matching", environment: "test", status: "Open", active_slot: "active",
      exception_class: "ExampleError", occurrences_count: 2, first_seen_at: Time.current, last_seen_at: Time.current
    )
    2.times do |index|
      matching.occurrences.create!(
        capture_id: "search-test-#{index}", occurred_at: Time.current,
        message: "Failed to process invoice", request_path: "/invoices"
      )
    end
    Errorwatch::Issue.create!(
      fingerprint: "other", environment: "test", status: "Archived", active_slot: "active",
      exception_class: "OtherError", occurrences_count: 0, first_seen_at: Time.current, last_seen_at: Time.current
    )
    query = {
      Errorwatch::IssuesController::SEARCH_FIELD => "invoice",
      "status_eq" => "Open"
    }

    ["/errorwatch/issues", "/errorwatch/poll"].each do |path|
      get path, params: { q: query }
      expect(response).to have_http_status(:success)
      expect(response.body).to include("ExampleError")
      expect(response.body).not_to include("OtherError")
      assert_select ".ew-table tbody tr", count: 1
    end

    get "/errorwatch/issues", params: {
      q: { Errorwatch::IssuesController::SEARCH_FIELD => "/invoices", "environment_eq" => "test" }
    }
    expect(response).to have_http_status(:success)
    assert_select ".ew-table tbody tr", count: 1
    assert_select ".ew-issue-link", text: /ExampleError/
  end

  it "preserves advanced filter values and shows the active count" do
    get "/errorwatch/issues", params: {
      q: { "environment_eq" => "test", "status_eq" => "Open", "exception_class_eq" => "" }
    }

    expect(response).to have_http_status(:success)
    assert_select "details.ew-advanced-filter" do
      assert_select "summary[aria-label='Advanced filters, 2 active']"
      assert_select ".ew-filter-count", text: "2"
      assert_select "input[name='q[environment_eq]'][value='test']"
      assert_select "select[name='q[status_eq]'] option[selected][value='Open']"
    end
  end

  it "clears search, advanced filters, and page from the reset filters link" do
    issue = Errorwatch::Issue.create!(
      fingerprint: "reset-filters", environment: "test", status: "Open", active_slot: "active",
      exception_class: "ResetTestError", occurrences_count: 0, first_seen_at: Time.current, last_seen_at: Time.current
    )

    get "/errorwatch/issues", params: { q: { status_eq: "Archived" }, page: 2 }
    expect(response).to have_http_status(:success)
    assert_select "a[aria-label='Reset all filters'][href='/errorwatch/issues']"
    assert_select ".ew-empty"

    get "/errorwatch/issues"
    expect(response).to have_http_status(:success)
    assert_select ".ew-issue-link[href='/errorwatch/issues/#{issue.id}']", text: /ResetTestError/
  end

  it "shows one occurrence with stable newer and older navigation" do
    issue = Errorwatch::Issue.create!(
      fingerprint: "detail-test", environment: "test", status: "Open", active_slot: "active",
      exception_class: "ExampleError", occurrences_count: 3, first_seen_at: Time.current, last_seen_at: Time.current
    )
    time = Time.current.change(usec: 0)
    older = issue.occurrences.create!(
      capture_id: "detail-old", occurred_at: time, message: "Older event", backtrace: "old frame"
    )
    middle = issue.occurrences.create!(
      capture_id: "detail-middle", occurred_at: time, message: "Middle event", backtrace: "middle frame"
    )
    frames = (1..12).map { |number| "frame-#{number}" }.join("\n")
    latest = issue.occurrences.create!(
      capture_id: "detail-new", occurred_at: time, message: "<script>Newest event</script>",
      backtrace: frames, context: {
        example: "<script>context</script>",
        errorwatch_client: { ip: "203.0.113.25", user_agent: "Mozilla/5.0 (Android 14; <script>agent</script>)" }
      }.to_json, request_path: "/test", http_method: "GET"
    )

    get "/errorwatch/issues/#{issue.id}"
    expect(response).to have_http_status(:success)
    assert_select ".ew-occurrence", count: 1
    assert_select ".ew-occurrence .ew-code-block", text: "<script>Newest event</script>"
    assert_select ".ew-occurrence script", count: 0
    assert_select ".ew-detail-sidebar .ew-event-context summary", text: "Additional context"
    assert_select ".ew-detail-main .ew-event-context", count: 0
    assert_select ".ew-event-context script", count: 0
    assert_select ".ew-event-context pre", text: /example/
    assert_select ".ew-client-info dd", text: "203.0.113.25"
    assert_select ".ew-client-info dd", text: "Android"
    assert_select ".ew-client-info script", count: 0
    assert_select ".ew-backtrace-preview", text: /frame-8/
    assert_select ".ew-backtrace-more:not([open]) summary", text: /Show remaining frames/
    assert_select ".ew-backtrace-more pre", text: frames
    assert_select ".ew-occurrence-meta dd", text: "GET /test"
    assert_select "nav[aria-label='Occurrence navigation'] a[rel='next'][href*='occurrence_id=#{middle.id}']"
    assert_select "nav[aria-label='Occurrence navigation'] a[rel='prev']", count: 0
    expect(response.body).not_to include("middle frame")
    expect(response.body).not_to include("old frame")

    get "/errorwatch/issues/#{issue.id}", params: { occurrence_id: middle.id }
    expect(response).to have_http_status(:success)
    assert_select ".ew-occurrence .ew-code-block", text: "Middle event"
    assert_select "a[rel='prev'][href*='occurrence_id=#{latest.id}']"
    assert_select "a[rel='next'][href*='occurrence_id=#{older.id}']"

    get "/errorwatch/issues/#{issue.id}", params: { occurrence_id: older.id }
    expect(response).to have_http_status(:success)
    assert_select "a[rel='next']", count: 0
    assert_select ".ew-backtrace", text: "old frame"
  end

  it "handles missing occurrences and rejects another issue's occurrence" do
    issue = Errorwatch::Issue.create!(
      fingerprint: "empty-detail", environment: "test", status: "Open", active_slot: "active",
      occurrences_count: 2, first_seen_at: Time.current, last_seen_at: Time.current
    )
    other = Errorwatch::Issue.create!(
      fingerprint: "other-detail", environment: "test", status: "Open", active_slot: "active",
      occurrences_count: 1, first_seen_at: Time.current, last_seen_at: Time.current
    )
    occurrence = other.occurrences.create!(
      capture_id: "other-issue-event", occurred_at: Time.current, message: "private event"
    )

    get "/errorwatch/issues/#{issue.id}"
    expect(response).to have_http_status(:success)
    assert_select ".ew-occurrence-empty", text: /No occurrence details available/
    expect(response.body).to include("2 total occurrences")

    get "/errorwatch/issues/#{issue.id}", params: { occurrence_id: occurrence.id }
    expect(response).to have_http_status(:not_found)
    assert_select ".ew-occurrence", count: 0
  end

  it "displays malformed legacy context without failing" do
    issue = Errorwatch::Issue.create!(
      fingerprint: "legacy-context", environment: "test", status: "Open", active_slot: "active",
      occurrences_count: 1, first_seen_at: Time.current, last_seen_at: Time.current
    )
    issue.occurrences.create!(
      capture_id: "legacy-context-event", occurred_at: Time.current, message: "old event",
      context: "legacy context"
    )

    get "/errorwatch/issues/#{issue.id}"
    expect(response).to have_http_status(:success)
    assert_select ".ew-detail-sidebar .ew-event-context pre", text: "legacy context"
    assert_select ".ew-client-info", count: 0
  end

  it "supports legacy search and exact environment filtering" do
    Errorwatch::Issue.create!(
      fingerprint: "legacy", environment: "production", status: "Open", active_slot: "active",
      exception_class: "LegacyError", occurrences_count: 0, first_seen_at: Time.current, last_seen_at: Time.current
    )

    get "/errorwatch/issues", params: { q: "LegacyError", environment: "test" }
    expect(response).to have_http_status(:success)
    assert_select ".ew-empty", text: "No issues found"
  end

  it "queues a worker for manual message capture" do
    assert_enqueued_with(job: Errorwatch::ProcessCaptureJob) do
      Errorwatch.capture_message("Test message", context: { source: "test" })
    end
  end

  it "captures unmatched routes" do
    assert_enqueued_with(job: Errorwatch::ProcessCaptureJob) do
      get "/service-worker"
    end

    expect(response).to have_http_status(:not_found)
  end

  it "updates valid statuses, rejects invalid statuses, and soft-deletes issues" do
    issue = Errorwatch::Issue.create!(
      fingerprint: "actions", environment: "test", status: "Open", active_slot: "active",
      occurrences_count: 0, first_seen_at: Time.current, last_seen_at: Time.current
    )

    get "/errorwatch/issues/#{issue.id}"
    token = response.parsed_body.at_css("meta[name='csrf-token']")["content"]
    headers = { "HTTP_X_CSRF_TOKEN" => token }

    patch "/errorwatch/issues/#{issue.id}", params: { status: "Resolved" }, headers: headers
    expect(response).to redirect_to("/errorwatch/issues/#{issue.id}")
    expect(issue.reload.status).to eq("Resolved")

    patch "/errorwatch/issues/#{issue.id}", params: { status: "Invalid" }, headers: headers
    expect(response).to have_http_status(:unprocessable_entity)
    expect(issue.reload.status).to eq("Resolved")

    delete "/errorwatch/issues/#{issue.id}", headers: headers
    expect(response).to redirect_to("/errorwatch/issues")
    expect(issue.reload.deleted_at).not_to be_nil
    expect(issue.active_slot).to be_nil
    get "/errorwatch/issues"
    assert_select ".ew-issue-link[href='/errorwatch/issues/#{issue.id}']", count: 0
  end

  it "filters issues by each supported time period" do
    issue = Errorwatch::Issue.create!(
      fingerprint: "time-filter", environment: "test", status: "Open", active_slot: "active",
      exception_class: "RecentError", occurrences_count: 0, first_seen_at: Time.current, last_seen_at: Time.current
    )

    %w[today 7d 30d month last_month quarter ytd].each do |period|
      get "/errorwatch/issues", params: { time: period }
      expect(response).to have_http_status(:success)
      expect(response.body).to include("RecentError")
    end

    issue.update!(last_seen_at: 2.years.ago)
    get "/errorwatch/issues", params: { time: "today" }
    expect(response.body).not_to include("RecentError")
  end

  it "denies dashboard access when the authorization policy raises" do
    previous = Errorwatch.configuration.dashboard_authorization
    Errorwatch.configuration.dashboard_authorization = ->(*) { raise "policy failure" }
    allow(Rails.logger).to receive(:error)

    get "/errorwatch/issues"
    expect(response).to have_http_status(:forbidden)
    expect(Rails.logger).to have_received(:error).with("Errorwatch dashboard authorization failed: RuntimeError")
  ensure
    Errorwatch.configuration.dashboard_authorization = previous
  end
end
