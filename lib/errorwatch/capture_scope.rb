module Errorwatch
  module CaptureScope
    KEY = :errorwatch_capture_scope

    def self.with_scope(isolate: false, suppress: false, request_env: nil)
      parent = Thread.current[KEY]
      return yield if parent && !isolate && !suppress

      scope = {
        seen: {}.compare_by_identity,
        suppressed: suppress || (parent && parent[:suppressed]),
        request_env: request_env || (parent && parent[:request_env])
      }
      Thread.current[KEY] = scope
      yield
    ensure
      if scope
        parent[:seen].merge!(scope[:seen]) if parent && !scope[:suppressed]
        Thread.current[KEY] = parent
      end
    end

    def self.capture(exception, context: {})
      scope = Thread.current[KEY]
      return if scope && (scope[:suppressed] || scope[:seen].key?(exception))

      scope[:seen][exception] = true if scope
      result = Capture.call(exception: exception, context: context)
      scope[:seen].delete(exception) if scope && !result
      result
    rescue StandardError => error
      Rails.logger.error("Errorwatch automatic capture failed: #{error.class}")
      nil
    end

    def self.client_context
      scope = Thread.current[KEY]
      return {} unless Errorwatch.configuration.capture_client_info && scope && scope[:request_env]

      request = ActionDispatch::Request.new(scope[:request_env])
      client = {}
      user_agent = request.user_agent.to_s[0, 1024]
      client[:user_agent] = user_agent unless user_agent.empty?
      begin
        ip = request.remote_ip.to_s
        client[:ip] = ip unless ip.empty?
      rescue StandardError => error
        Rails.logger.error("Errorwatch client IP capture failed: #{error.class}")
      end
      client
    rescue StandardError => error
      Rails.logger.error("Errorwatch client information capture failed: #{error.class}")
      {}
    end
  end
end
