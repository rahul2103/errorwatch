# frozen_string_literal: true

RSpec.describe Errorwatch::Capture do
  it "redacts and bounds nested context and backtraces" do
    previous = Errorwatch.configuration.redaction_patterns
    Errorwatch.configuration.redaction_patterns = [/secret/, "unchanged"]
    error = StandardError.new("secret unchanged")
    error.set_backtrace(["secret frame"])

    snapshot = described_class.call(
      exception: error,
      context: { items: ["secret", { a: { b: { c: "too deep" } } }] },
      capture_id: "redaction"
    )

    expect(snapshot[:message]).to eq("[FILTERED] unchanged")
    expect(snapshot[:backtrace]).to eq("[FILTERED] frame")
    expect(snapshot[:context]["items"]).to eq(["[FILTERED]", { "a" => { "b" => { "c" => "[TRUNCATED]" } } }])
  ensure
    Errorwatch.configuration.redaction_patterns = previous
  end

  it "captures with an empty context when conversion is unavailable or fails" do
    without_conversion = Object.new
    def without_conversion.[](_key); end
    broken_conversion = Object.new
    def broken_conversion.[](_key); end
    def broken_conversion.to_h = raise("bad context")

    [without_conversion, broken_conversion].each do |context|
      snapshot = described_class.call(message: "test", context: context)
      expect(snapshot[:context]).to eq({})
    end
  end
end
