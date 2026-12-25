# frozen_string_literal: true

RSpec.describe Errorwatch::Issue do
  subject(:issue) do
    described_class.new(
      fingerprint: "example-fingerprint",
      environment: "test",
      status: "Open",
      occurrences_count: 0
    )
  end

  it "accepts a valid issue" do
    expect(issue).to be_valid
  end

  %i[fingerprint environment status].each do |attribute|
    it "requires #{attribute}" do
      issue.public_send("#{attribute}=", nil)

      expect(issue).not_to be_valid
      expect(issue.errors[attribute]).to be_present
    end
  end

  it "accepts supported statuses and rejects other statuses" do
    %w[Open Resolved Archived].each do |status|
      issue.status = status
      expect(issue).to be_valid
    end

    issue.status = "Invalid"
    expect(issue).not_to be_valid
    expect(issue.errors[:status]).to be_present
  end

  it "requires a non-negative integer occurrence count" do
    [-1, 1.5, nil].each do |count|
      issue.occurrences_count = count
      expect(issue).not_to be_valid
      expect(issue.errors[:occurrences_count]).to be_present
    end

    issue.occurrences_count = 2
    expect(issue).to be_valid
  end

  it "prevents deleting an issue with occurrences" do
    issue.save!
    occurrence = issue.occurrences.create!(capture_id: "associated-event", occurred_at: Time.current)

    expect { issue.destroy! }.to raise_error(ActiveRecord::DeleteRestrictionError)
    expect(described_class.exists?(issue.id)).to be(true)
    expect(Errorwatch::Occurrence.exists?(occurrence.id)).to be(true)
  end

  it "does not allow searching non-whitelisted attributes" do
    expect { described_class.ransack!(deleted_at_eq: Time.current) }
      .to raise_error(Ransack::InvalidSearchError)
  end
end
