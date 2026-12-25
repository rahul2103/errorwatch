# frozen_string_literal: true

module FrameworkFailureSpecFixtures
  class Channel
    def unsubscribe_from_channel
      raise "unsubscribe failed"
    end
  end

  class Connection
    def dispatch_websocket_message
      raise "dispatch failed"
    end

    def handle_close
      raise "close failed"
    end
  end

  class HandledJob < ActiveJob::Base
    rescue_from(StandardError) { |_error| :handled }

    def perform
      raise "job failed"
    end
  end

  Channel.prepend(Errorwatch::CableCapture)
  Connection.prepend(Errorwatch::CableConnectionCapture)
end

RSpec.describe "Framework capture failure handling" do
  before do
    allow(Rails.logger).to receive(:error)
  end

  it "records an exception supplied by Rack without changing the response" do
    error = StandardError.new("rendered error")
    env = Rack::MockRequest.env_for("/example")
    env["action_dispatch.exception"] = error
    response = [500, {}, ["error"]]
    middleware = Errorwatch::RackMiddleware.new(->(_) { response })
    allow(Errorwatch::CaptureScope).to receive(:capture)

    expect(middleware.call(env)).to eq(response)
    expect(Errorwatch::CaptureScope).to have_received(:capture).with(
      error, context: hash_including(method: "GET", path: "/example")
    )
  end

  it "preserves a Rack exception even if constructing its capture context fails" do
    error = StandardError.new("application failure")
    middleware = Errorwatch::RackMiddleware.new(->(_) { raise error })
    allow(ActionDispatch::Request).to receive(:new).and_raise("invalid environment")

    expect { middleware.call({}) }.to raise_error(error)
    expect(Rails.logger).to have_received(:error).with("Errorwatch request capture failed: RuntimeError")
  end

  it "captures an unmatched Rack route without changing the 404 response" do
    response = [404, {}, ["not found"]]
    middleware = Errorwatch::RackMiddleware.new(->(_) { response })
    allow(Errorwatch::CaptureScope).to receive(:capture)

    expect(middleware.call(Rack::MockRequest.env_for("/missing"))).to eq(response)
    expect(Errorwatch::CaptureScope).to have_received(:capture).with(
      an_instance_of(ActionController::RoutingError), context: hash_including(method: "GET", path: "/missing")
    )
  end

  it "preserves handled controller errors if capture fails" do
    handlers = Errorwatch::IssuesController.rescue_handlers
    Errorwatch::IssuesController.rescue_from(StandardError) { render plain: "handled", status: :not_found }
    allow(Errorwatch::Issue).to receive(:find).and_raise("controller failure")
    allow(Errorwatch::CaptureScope).to receive(:capture).and_raise("capture failed")

    session = ActionDispatch::Integration::Session.new(Rails.application)
    session.get("/errorwatch/issues/1")
    expect(session.response).to have_http_status(:not_found)
    expect(session.response.body).to eq("handled")
    expect(Rails.logger).to have_received(:error).with("Errorwatch controller capture failed: RuntimeError")
  ensure
    Errorwatch::IssuesController.rescue_handlers = handlers
  end

  it "preserves handled Active Job errors if capture fails" do
    allow(Errorwatch::CaptureScope).to receive(:capture).and_raise("capture failed")
    expect(FrameworkFailureSpecFixtures::HandledJob.perform_now).to be_a(RuntimeError)
    expect(Rails.logger).to have_received(:error).with("Errorwatch Active Job capture failed: RuntimeError")
  end

  it "logs failures in request and job notification subscribers" do
    allow(Errorwatch::CaptureScope).to receive(:capture).and_raise("capture failed")
    error = StandardError.new("original failure")
    ActiveSupport::Notifications.instrument("process_action.action_controller", exception_object: error)
    ActiveSupport::Notifications.instrument("perform.active_job", exception_object: error)

    expect(Rails.logger).to have_received(:error).with("Errorwatch request capture failed: RuntimeError")
    expect(Rails.logger).to have_received(:error).with("Errorwatch Active Job capture failed: RuntimeError")
  end

  it "captures channel unsubscribe and connection dispatch and close failures" do
    allow(Errorwatch::CaptureScope).to receive(:capture)

    expect { FrameworkFailureSpecFixtures::Channel.new.unsubscribe_from_channel }.to raise_error("unsubscribe failed")
    connection = FrameworkFailureSpecFixtures::Connection.new
    expect { connection.dispatch_websocket_message }.to raise_error("dispatch failed")
    expect { connection.send(:handle_close) }.to raise_error("close failed")
    expect(Errorwatch::CaptureScope).to have_received(:capture).exactly(3).times
  end
end
