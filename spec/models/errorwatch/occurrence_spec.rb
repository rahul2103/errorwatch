# frozen_string_literal: true

RSpec.describe Errorwatch::Occurrence do
  let(:issue) do
    Errorwatch::Issue.create!(
      fingerprint: "occurrence-spec", environment: "test", status: "Open", occurrences_count: 0
    )
  end

  def new_occurrence(**attributes)
    described_class.new({ issue: issue, capture_id: "event-1", occurred_at: Time.current }.merge(attributes))
  end

  it "requires a capture ID" do
    occurrence = new_occurrence(capture_id: nil)

    expect(occurrence).not_to be_valid
    expect(occurrence.errors[:capture_id]).to be_present
  end

  it "rejects duplicate capture IDs" do
    new_occurrence.save!
    duplicate = new_occurrence

    expect(duplicate).not_to be_valid
    expect(duplicate.errors[:capture_id]).to be_present
  end

  it "belongs to its issue" do
    occurrence = new_occurrence
    occurrence.save!

    expect(occurrence.reload.issue).to eq(issue)
    expect(issue.occurrences).to include(occurrence)
  end

  describe "#parsed_context" do
    it "returns an empty hash for missing context" do
      expect(new_occurrence(context: nil).parsed_context).to eq({})
      expect(new_occurrence(context: "").parsed_context).to eq({})
    end

    it "parses a JSON object with nested values" do
      occurrence = new_occurrence(context: '{"source":"job","details":{"attempt":2}}')

      expect(occurrence.parsed_context).to eq("source" => "job", "details" => { "attempt" => 2 })
    end

    it "logs malformed JSON and returns nil" do
      allow(Rails.logger).to receive(:warn)
      occurrence = new_occurrence(context: "{invalid")

      expect(occurrence.parsed_context).to be_nil
      expect(Rails.logger).to have_received(:warn).with("Errorwatch occurrence context is invalid JSON")
    end

    it "logs JSON that is not an object and returns nil" do
      allow(Rails.logger).to receive(:warn)
      occurrence = new_occurrence(context: '["not an object"]')

      expect(occurrence.parsed_context).to be_nil
      expect(Rails.logger).to have_received(:warn).with("Errorwatch occurrence context is not an object")
    end
  end

  describe ".client_os" do
    {
      "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)" => "iOS",
      "Mozilla/5.0 (Linux; Android 14)" => "Android",
      "Mozilla/5.0 (X11; CrOS x86_64)" => "ChromeOS",
      "Mozilla/5.0 (Windows NT 10.0)" => "Windows",
      "Mozilla/5.0 (Macintosh; Intel Mac OS X)" => "macOS",
      "Mozilla/5.0 (X11; Linux x86_64)" => "Linux",
      "Example client" => "Unknown"
    }.each do |user_agent, operating_system|
      it "identifies #{operating_system} from its user agent" do
        expect(described_class.client_os(user_agent)).to eq(operating_system)
      end
    end

    it "returns Unknown when the user agent is missing" do
      expect(described_class.client_os(nil)).to eq("Unknown")
    end
  end

  it "does not allow searching non-whitelisted attributes" do
    expect { described_class.ransack!(capture_id_eq: "event-1") }
      .to raise_error(Ransack::InvalidSearchError)
  end
end
