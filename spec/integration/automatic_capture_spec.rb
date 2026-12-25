# frozen_string_literal: true

require "action_cable/channel/test_case"

module CaptureSpecFixtures
  class Failure < StandardError; end

  class FailureJob < ActiveJob::Base
    def perform
      raise Failure, "job failed"
    end
  end

  class NonStandardJob < ActiveJob::Base
    def perform
      raise NotImplementedError, "not implemented"
    end
  end

  class RetryJob < ActiveJob::Base
    retry_on Failure, wait: 0, attempts: 2

    def perform
      raise Failure, "retry failed"
    end
  end

  class DiscardJob < ActiveJob::Base
    discard_on Failure

    def perform
      raise Failure, "discarded"
    end
  end

  class HandledJob < ActiveJob::Base
    rescue_from(Failure) { |_error| :handled }

    def perform
      raise Failure, "handled job"
    end
  end

  class FailingQueue
    def enqueue(_job)
      raise Failure, "enqueue failed"
    end

    def enqueue_at(job, _timestamp)
      enqueue(job)
    end
  end

  class EnqueueJob < ActiveJob::Base
    self.queue_adapter = FailingQueue.new

    def perform; end
  end

  class HandledFailingQueue < FailingQueue
    def enqueue(_job)
      raise ActiveJob::EnqueueError, "handled enqueue failure"
    end
  end

  class HandledEnqueueJob < ActiveJob::Base
    self.queue_adapter = HandledFailingQueue.new

    def perform; end
  end

  class FailingDelivery
    def initialize(_settings = {}); end

    def deliver!(_mail)
      raise Failure, "delivery failed"
    end
  end

  class TestMailer < ActionMailer::Base
    add_delivery_method :errorwatch_failure, FailingDelivery
    self.delivery_method = :errorwatch_failure

    def processing_failure(_secret)
      raise Failure, "processing failed"
    end

    def delivery_failure(_secret)
      mail(to: "private@example.com", from: "sender@example.com", subject: "private", body: "private")
    end
  end

  class HandledMailer < ActionMailer::Base
    rescue_from(Failure) { |_error| :handled }

    def failure
      raise Failure, "handled mailer"
    end
  end

  class SuccessMailer < ActionMailer::Base
    def welcome(recipient:)
      mail(to: recipient, from: "sender@example.com", subject: "Welcome", body: "Hello")
    end
  end

  class MailerJob < ActiveJob::Base
    def perform
      TestMailer.processing_failure("private argument").deliver_now
    end
  end

  class TestChannel < ActionCable::Channel::Base
    def subscribed
      raise Failure, "subscription failed" if params[:fail]
    end

    def fail_action(_data)
      raise Failure, "channel action failed"
    end
  end

  class HandledChannel < ActionCable::Channel::Base
    rescue_from(Failure) { |_error| :handled }

    def fail_action(_data)
      raise Failure, "handled channel"
    end
  end

  class TestConnection < ActionCable::Connection::Base
    def connect
      raise Failure, "connection failed"
    end
  end
end

RSpec.describe "Automatic capture", type: :request do
  def captured_snapshots
    enqueued_jobs.select { |job| job[:job] == Errorwatch::ProcessCaptureJob }.map { |job| job[:args].first }
  end

  it "captures a controller exception once without changing propagation" do
    allow(Errorwatch::Issue).to receive(:find).and_raise(CaptureSpecFixtures::Failure, "controller failed")

    expect { get "/errorwatch/issues/1" }.to raise_error(CaptureSpecFixtures::Failure, "controller failed")
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["controller failed"])
  end

  it "persists client information for a reported request error without duplicates" do
    headers = {
      "REMOTE_ADDR" => "127.0.0.1",
      "HTTP_X_FORWARDED_FOR" => "203.0.113.25",
      "HTTP_USER_AGENT" => "Mozilla/5.0 (Android 14)"
    }
    allow(Errorwatch::Issue).to receive(:find) do
      error = CaptureSpecFixtures::Failure.new("request client failure")
      Rails.error.report(error)
      raise error
    end

    perform_enqueued_jobs(only: Errorwatch::ProcessCaptureJob) do
      expect { get "/errorwatch/issues/1", headers: headers }.to raise_error(CaptureSpecFixtures::Failure)
    end
    allow(Errorwatch::Issue).to receive(:find).and_call_original

    occurrence = Errorwatch::Occurrence.find_by!(message: "request client failure")
    expect(Errorwatch::Occurrence.where(message: "request client failure").count).to eq(1)
    expect(occurrence.parsed_context["errorwatch_client"]).to eq(
      "ip" => "203.0.113.25", "user_agent" => "Mozilla/5.0 (Android 14)"
    )
    get "/errorwatch/issues/#{occurrence.issue_id}"
    expect(response).to have_http_status(:success)
    expect(response.body).to include("203.0.113.25", "Android")
  end

  it "can disable client information collection" do
    previous = Errorwatch.configuration.capture_client_info
    Errorwatch.configuration.capture_client_info = false
    get "/service-worker", headers: { "HTTP_USER_AGENT" => "private user agent" }

    expect(captured_snapshots.size).to eq(1)
    expect(captured_snapshots.first["context"]).not_to have_key("errorwatch_client")
  ensure
    Errorwatch.configuration.capture_client_info = previous
  end

  it "captures unmatched route client information without leaking it to later jobs" do
    get "/service-worker", headers: {
      "REMOTE_ADDR" => "203.0.113.42", "HTTP_USER_AGENT" => "Mozilla/5.0 (Windows NT 10.0)"
    }
    expect(response).to have_http_status(:not_found)
    expect(captured_snapshots.first["context"]["errorwatch_client"].slice("ip", "user_agent")).to eq(
      "ip" => "203.0.113.42", "user_agent" => "Mozilla/5.0 (Windows NT 10.0)"
    )
    expect { CaptureSpecFixtures::FailureJob.perform_now }.to raise_error(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.last["context"]).not_to have_key("errorwatch_client")
  end

  it "captures controller rescue_from without changing the response" do
    handlers = Errorwatch::IssuesController.rescue_handlers
    Errorwatch::IssuesController.rescue_from(CaptureSpecFixtures::Failure) { render plain: "handled", status: :not_found }
    allow(Errorwatch::Issue).to receive(:find).and_raise(CaptureSpecFixtures::Failure, "handled controller")

    get "/errorwatch/issues/1"
    expect(response).to have_http_status(:not_found)
    expect(response.body).to eq("handled")
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["handled controller"])
  ensure
    Errorwatch::IssuesController.rescue_handlers = handlers
  end

  it "captures an unhandled job failure once and preserves the exception" do
    expect { CaptureSpecFixtures::FailureJob.perform_now }.to raise_error(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.size).to eq(1)
    expect(captured_snapshots.first["job_class"]).to eq("CaptureSpecFixtures::FailureJob")
  end

  it "captures an exception outside StandardError without swallowing it" do
    expect { CaptureSpecFixtures::NonStandardJob.perform_now }.to raise_error(NotImplementedError)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["not implemented"])
  end

  it "persists an automatically captured job failure" do
    expect {
      perform_enqueued_jobs(only: Errorwatch::ProcessCaptureJob) do
        expect { CaptureSpecFixtures::FailureJob.perform_now }.to raise_error(CaptureSpecFixtures::Failure)
      end
    }.to change(Errorwatch::Issue, :count).by(1).and change(Errorwatch::Occurrence, :count).by(1)
    issue = Errorwatch::Issue.find_by!(exception_class: "CaptureSpecFixtures::Failure")
    expect(issue.occurrences.first.message).to eq("job failed")
  end

  it "captures each retry attempt once including the terminal failure" do
    job = CaptureSpecFixtures::RetryJob.new
    job.perform_now
    expect { job.perform_now }.to raise_error(CaptureSpecFixtures::Failure)

    expect(captured_snapshots.size).to eq(2)
    expect(captured_snapshots.map { |snapshot| snapshot["capture_id"] }.uniq.size).to eq(2)
    expect(captured_snapshots.map { |snapshot| snapshot["context"]["attempt"] }).to eq(%w[1 2])
  end

  it "captures a discarded job without changing its handled result" do
    CaptureSpecFixtures::DiscardJob.perform_now
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["discarded"])
  end

  it "captures a custom handled job failure" do
    expect(CaptureSpecFixtures::HandledJob.perform_now).to be_a(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["handled job"])
  end

  it "captures an application job enqueue failure without changing the exception" do
    expect { CaptureSpecFixtures::EnqueueJob.perform_later }.to raise_error(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["enqueue failed"])
  end

  it "captures an enqueue error handled by Active Job without changing its result" do
    expect(CaptureSpecFixtures::HandledEnqueueJob.perform_later).to eq(false)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["handled enqueue failure"])
  end

  it "captures mailer processing and delivery errors without mail arguments" do
    expect { CaptureSpecFixtures::TestMailer.processing_failure("private argument").deliver_now }
      .to raise_error(CaptureSpecFixtures::Failure)
    expect { CaptureSpecFixtures::TestMailer.delivery_failure("private argument").deliver_now }
      .to raise_error(CaptureSpecFixtures::Failure)

    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["processing failed", "delivery failed"])
    expect(captured_snapshots.inspect).not_to match(/private argument|private@example.com/)
  end

  it "preserves successful mail delivery with keyword arguments" do
    mail = CaptureSpecFixtures::SuccessMailer.welcome(recipient: "recipient@example.com").deliver_now
    expect(mail.to).to eq(["recipient@example.com"])
    expect(mail.subject).to eq("Welcome")
    expect(captured_snapshots).to be_empty
  end

  it "does not duplicate a mailer failure propagated through a job" do
    expect { CaptureSpecFixtures::MailerJob.perform_now }.to raise_error(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["processing failed"])
  end

  it "captures a mailer rescue_from only once" do
    CaptureSpecFixtures::HandledMailer.failure.deliver_now
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["handled mailer"])
  end

  it "captures Rails error reports without the reporter context" do
    Rails.error.report(CaptureSpecFixtures::Failure.new("reported"), context: { secret: "private argument" })
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["reported"])
    expect(captured_snapshots.inspect).not_to include("private argument")
  end

  it "does not recursively capture failures in the Errorwatch worker" do
    allow(Errorwatch::CaptureProcessor).to receive(:call).and_raise(CaptureSpecFixtures::Failure, "worker failed")
    expect { Errorwatch::ProcessCaptureJob.perform_now({}) }.to raise_error(CaptureSpecFixtures::Failure)
    expect(captured_snapshots).to be_empty
  end

  it "fails open when the capture job cannot be enqueued" do
    allow(Errorwatch::ProcessCaptureJob).to receive(:perform_later).and_raise("queue unavailable")
    expect(Errorwatch.capture_exception(CaptureSpecFixtures::Failure.new("original failure"))).to be_nil
    expect { CaptureSpecFixtures::FailureJob.perform_now }.to raise_error(CaptureSpecFixtures::Failure)
  end

  it "does not recursively report errors raised while enqueueing its own worker" do
    allow(Errorwatch::ProcessCaptureJob).to receive(:perform_later) do
      Rails.error.report(CaptureSpecFixtures::Failure.new("queue failed"))
      raise "queue unavailable"
    end
    expect(Errorwatch.capture_exception(CaptureSpecFixtures::Failure.new("original failure"))).to be_nil
    expect(captured_snapshots).to be_empty
  end

  it "fails open when capture enqueue is aborted" do
    allow(Errorwatch::ProcessCaptureJob).to receive(:perform_later).and_return(false)
    expect(Errorwatch.capture_exception(CaptureSpecFixtures::Failure.new("original failure"))).to be_nil
  end

  it "captures a subscription failure without swallowing it" do
    connection = ActionCable::Channel::ConnectionStub.new
    channel = CaptureSpecFixtures::TestChannel.new(connection, "test", { fail: true })
    expect { channel.subscribe_to_channel }.to raise_error(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["subscription failed"])
  end

  it "captures a channel action failure without recording the payload" do
    connection = ActionCable::Channel::ConnectionStub.new
    channel = CaptureSpecFixtures::TestChannel.new(connection, "test", {})
    channel.subscribe_to_channel
    expect { channel.perform_action("action" => "fail_action", "secret" => "private argument") }
      .to raise_error(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["channel action failed"])
    expect(captured_snapshots.inspect).not_to include("private argument")
  end

  it "captures a handled channel error without changing its result" do
    connection = ActionCable::Channel::ConnectionStub.new
    channel = CaptureSpecFixtures::HandledChannel.new(connection, "test", {})
    expect(channel.perform_action("action" => "fail_action")).to be_a(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["handled channel"])
  end

  it "captures a connection callback failure" do
    cable = CaptureSpecFixtures::TestConnection.new(ActionCable.server, Rack::MockRequest.env_for("http://example.org/cable"))
    expect { cable.send(:handle_open) }.to raise_error(CaptureSpecFixtures::Failure)
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["connection failed"])
  end

  it "captures once when a connection handles a failed subscription" do
    cable = CaptureSpecFixtures::TestConnection.new(ActionCable.server, Rack::MockRequest.env_for("http://example.org/cable"))
    cable.handle_channel_command(
      "command" => "subscribe",
      "identifier" => '{"channel":"CaptureSpecFixtures::TestChannel","fail":true}'
    )
    expect(captured_snapshots.map { |snapshot| snapshot["message"] }).to eq(["subscription failed"])
  end
end
