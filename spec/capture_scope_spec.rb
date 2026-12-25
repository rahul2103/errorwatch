# frozen_string_literal: true

RSpec.describe Errorwatch::CaptureScope do
  let(:exception) { StandardError.new("failure") }

  before do
    allow(Errorwatch::Capture).to receive(:call).and_return({ capture_id: "captured" })
  end

  it "captures an exception only once within nested scopes" do
    described_class.with_scope do
      described_class.capture(exception)
      described_class.with_scope { described_class.capture(exception) }
    end

    expect(Errorwatch::Capture).to have_received(:call).once
  end

  it "treats isolated job attempts separately and deduplicates their parent" do
    described_class.with_scope do
      2.times { described_class.with_scope(isolate: true) { described_class.capture(exception) } }
      described_class.capture(exception)
    end

    expect(Errorwatch::Capture).to have_received(:call).twice
  end

  it "suppresses nested capture for the internal worker and restores the scope" do
    described_class.with_scope do
      described_class.with_scope(isolate: true, suppress: true) do
        described_class.with_scope(isolate: true) { described_class.capture(exception) }
      end
      described_class.capture(exception)
    end

    expect(Errorwatch::Capture).to have_received(:call).once
  end

  it "allows another attempt when enqueueing a capture fails" do
    allow(Errorwatch::Capture).to receive(:call).and_return(nil, { capture_id: "captured" })

    described_class.with_scope do
      2.times { described_class.capture(exception) }
    end

    expect(Errorwatch::Capture).to have_received(:call).twice
  end

  it "keeps the user agent when determining the IP fails" do
    request = instance_double(ActionDispatch::Request, user_agent: "Example agent")
    logger = instance_double(ActiveSupport::Logger)
    allow(ActionDispatch::Request).to receive(:new).and_return(request)
    allow(Rails).to receive(:logger).and_return(logger)
    allow(request).to receive(:remote_ip).and_raise(StandardError, "invalid IP")
    allow(logger).to receive(:error)

    described_class.with_scope(request_env: {}) do
      expect(described_class.client_context).to eq(user_agent: "Example agent")
    end
    expect(logger).to have_received(:error).with("Errorwatch client IP capture failed: StandardError")
  end

  it "logs unexpected automatic capture failures" do
    allow(Errorwatch::Capture).to receive(:call).and_raise(StandardError, "capture failed")
    allow(Rails.logger).to receive(:error)

    expect(described_class.capture(exception)).to be_nil
    expect(Rails.logger).to have_received(:error).with("Errorwatch automatic capture failed: StandardError")
  end

  it "logs client information failures and returns no client information" do
    allow(ActionDispatch::Request).to receive(:new).and_raise(StandardError, "invalid request")
    allow(Rails.logger).to receive(:error)

    described_class.with_scope(request_env: {}) do
      expect(described_class.client_context).to eq({})
    end
    expect(Rails.logger).to have_received(:error).with("Errorwatch client information capture failed: StandardError")
  end
end
