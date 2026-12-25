require "digest"

module Errorwatch
  class CaptureProcessor
    def self.call(snapshot)
      new(snapshot).call
    end

    def initialize(snapshot)
      @snapshot = snapshot.with_indifferent_access
    end

    def call
      occurred_at = Time.iso8601(@snapshot[:occurred_at])
      fingerprint = fingerprint_for

      Issue.transaction do
        issue = Issue.lock.find_by(
          fingerprint: fingerprint,
          environment: @snapshot[:environment],
          active_slot: "active"
        )

        issue ||= create_issue(fingerprint)
        issue_status_update(issue)

        unless Occurrence.exists?(capture_id: @snapshot[:capture_id])
          issue.occurrences.create!(
            capture_id: @snapshot[:capture_id],
            message: @snapshot[:message],
            backtrace: @snapshot[:backtrace],
            occurred_at: occurred_at,
            request_id: @snapshot[:request_id],
            request_path: @snapshot[:request_path],
            http_method: @snapshot[:http_method],
            job_class: @snapshot[:job_class],
            context: JSON.generate(@snapshot[:context] || {})
          )
          issue.update!(
            occurrences_count: issue.occurrences_count + 1,
            first_seen_at: [issue.first_seen_at, occurred_at].compact.min,
            last_seen_at: [issue.last_seen_at, occurred_at].compact.max
          )
        end
      end
    rescue ActiveRecord::RecordNotUnique
      issue = Issue.find_by(
        fingerprint: fingerprint_for,
        environment: @snapshot[:environment],
        active_slot: "active"
      )
      retry if issue
      raise
    end

    private

    def create_issue(fingerprint)
      Issue.create!(
        fingerprint: fingerprint,
        active_slot: "active",
        environment: @snapshot[:environment],
        exception_class: @snapshot[:exception_class],
        status: "Open",
        occurrences_count: 0,
        first_seen_at: Time.iso8601(@snapshot[:occurred_at]),
        last_seen_at: Time.iso8601(@snapshot[:occurred_at])
      )
    rescue ActiveRecord::RecordNotUnique
      raise
    end

    def issue_status_update(issue)
      issue.update!(status: "Open") if issue.status == "Resolved"
    end

    def fingerprint_for
      if @snapshot[:exception_class].present?
        backtrace = @snapshot[:backtrace].to_s.lines.first.to_s
        location = backtrace.strip.presence || "unknown"
        Digest::SHA256.hexdigest("#{@snapshot[:environment]}|#{@snapshot[:exception_class]}|#{location}")
      else
        message = @snapshot[:message].to_s.gsub(/\d+/, "N").strip
        Digest::SHA256.hexdigest("#{@snapshot[:environment]}|message|#{message}")
      end
    end
  end
end
