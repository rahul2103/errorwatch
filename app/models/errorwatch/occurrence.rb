module Errorwatch
  class Occurrence < ActiveRecord::Base
    self.table_name = "ew_occurrences"

    belongs_to :issue, class_name: "Errorwatch::Issue"

    validates :capture_id, presence: true, uniqueness: true
  end
end
