module Errorwatch
  class Capture
    MAX_SIZE = 64 * 1024

    def self.call(exception: nil, message: nil, context: {}, capture_id: nil)
      new(exception: exception, message: message, context: context, capture_id: capture_id).call
    end

    def initialize(exception:, message:, context:, capture_id:)
      @exception = exception
      @message = message
      @context = context
      @capture_id = capture_id || SecureRandom.uuid
    end

    def call
      return nil unless Errorwatch.configuration.capture_enabled

      context = sanitize_context(@context)
      client = CaptureScope.client_context
      context["errorwatch_client"] = sanitize_context(client) unless client.empty?

      snapshot = {
        capture_id: @capture_id,
        occurred_at: Time.current.iso8601,
        environment: Rails.env,
        exception_class: @exception&.class&.name,
        message: sanitize_text(@exception ? @exception.message : @message),
        backtrace: sanitize_backtrace(@exception&.backtrace),
        context: context,
        request_id: @context[:request_id] || @context["request_id"],
        request_path: @context[:path] || @context["path"],
        http_method: @context[:method] || @context["method"],
        job_class: @context[:job_class] || @context["job_class"]
      }

      enqueued = CaptureScope.with_scope(suppress: true) { ProcessCaptureJob.perform_later(snapshot) }
      raise "Errorwatch capture job was not enqueued" unless enqueued
      snapshot
    rescue StandardError => error
      Rails.logger.error("Errorwatch capture failed: #{error.class}")
      nil
    end

    private

    def sanitize_text(value)
      text = value.to_s[0, MAX_SIZE]
      Errorwatch.configuration.redaction_patterns.each do |pattern|
        replacement = pattern.is_a?(Regexp) ? "[FILTERED]" : pattern.to_s
        text = text.gsub(pattern, replacement) if pattern
      end
      text
    end

    def sanitize_backtrace(backtrace)
      return nil unless backtrace

      sanitize_text(Array(backtrace).first(100).join("\n"))
    end

    def sanitize_context(context)
      return {} unless context.respond_to?(:to_h)

      sanitize_value(context.to_h, depth: 0)
    rescue StandardError
      {}
    end

    def sanitize_value(value, depth:)
      return "[TRUNCATED]" if depth >= 5

      case value
      when Hash
        value.first(100).each_with_object({}) do |(key, item), result|
          result[sanitize_text(key)] = sanitize_value(item, depth: depth + 1)
        end
      when Array
        value.first(100).map { |item| sanitize_value(item, depth: depth + 1) }
      else
        sanitize_text(value)
      end
    end
  end
end
