module Errorwatch
  class Occurrence < ActiveRecord::Base
    self.table_name = "ew_occurrences"

    belongs_to :issue, class_name: "Errorwatch::Issue"

    validates :capture_id, presence: true, uniqueness: true

    def parsed_context
      return {} if context.blank?

      parsed = JSON.parse(context)
      return parsed if parsed.is_a?(Hash)

      Rails.logger.warn("Errorwatch occurrence context is not an object")
      nil
    rescue JSON::ParserError
      Rails.logger.warn("Errorwatch occurrence context is invalid JSON")
      nil
    end

    def self.client_os(user_agent)
      case user_agent.to_s
      when /iPhone|iPad|iPod/i then "iOS"
      when /Android/i then "Android"
      when /CrOS/i then "ChromeOS"
      when /Windows/i then "Windows"
      when /Macintosh|Mac OS X/i then "macOS"
      when /Linux/i then "Linux"
      else "Unknown"
      end
    end

    def self.ransackable_attributes(_auth_object = nil)
      %w[message request_path]
    end

    def self.ransackable_associations(_auth_object = nil)
      []
    end
  end
end
