module Errorwatch
  class Issue < ActiveRecord::Base
    self.table_name = "ew_issue"

    has_many :occurrences, class_name: "Errorwatch::Occurrence", foreign_key: :issue_id, dependent: :restrict_with_exception

    validates :fingerprint, :environment, :status, presence: true
    validates :status, inclusion: { in: %w[Open Resolved Archived] }
    validates :occurrences_count, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

    def self.ransackable_attributes(_auth_object = nil)
      %w[exception_class environment fingerprint status]
    end

    def self.ransackable_associations(_auth_object = nil)
      %w[occurrences]
    end
  end
end
