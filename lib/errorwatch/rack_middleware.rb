module Errorwatch
  class RackMiddleware
    def initialize(app)
      @app = app
    end

    def call(env)
      capture_id = env["errorwatch.capture_id"] || SecureRandom.uuid
      env["errorwatch.capture_id"] = capture_id

      response = @app.call(env)

      exception = env["action_dispatch.exception"]
      if exception.is_a?(Exception)
        capture_exception(exception, env, capture_id)
      elsif response.first == 404
        routing_error = ActionController::RoutingError.new(
          "No route matches [#{env["REQUEST_METHOD"]}] #{env["PATH_INFO"].to_s}"
        )
        routing_error.set_backtrace(caller)
        capture_exception(routing_error, env, capture_id)
      end

      response
    rescue Exception => exception
      capture_exception(exception, env, capture_id)
      raise
    end

    private

    def capture_exception(exception, env, capture_id)
      request = ActionDispatch::Request.new(env)
      context = {
        request_id: request.request_id,
        method: request.request_method,
        path: request.path
      }

      Capture.call(exception: exception, context: context, capture_id: capture_id)
    rescue StandardError => error
      Rails.logger.error("Errorwatch request capture failed: #{error.class}")
    end
  end
end
