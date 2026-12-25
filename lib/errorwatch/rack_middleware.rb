module Errorwatch
  class RackMiddleware
    def initialize(app)
      @app = app
    end

    def call(env)
      CaptureScope.with_scope(request_env: env) { call_with_capture(env) }
    end

    private

    def call_with_capture(env)
      response = @app.call(env)

      exception = env["action_dispatch.exception"]
      route_parameters = env["action_dispatch.request.path_parameters"]
      if exception.is_a?(Exception)
        capture_exception(exception, env)
      elsif response.first == 404 && !(route_parameters.is_a?(Hash) && route_parameters.key?(:controller))
        routing_error = ActionController::RoutingError.new(
          "No route matches [#{env["REQUEST_METHOD"]}] #{env["PATH_INFO"].to_s}"
        )
        routing_error.set_backtrace(caller)
        capture_exception(routing_error, env)
      end

      response
    rescue Exception => exception
      capture_exception(exception, env)
      raise
    end

    def capture_exception(exception, env)
      request = ActionDispatch::Request.new(env)
      context = {
        request_id: request.request_id,
        method: request.request_method,
        path: request.path
      }

      CaptureScope.capture(exception, context: context)
    rescue StandardError => error
      Rails.logger.error("Errorwatch request capture failed: #{error.class}")
    end
  end
end
