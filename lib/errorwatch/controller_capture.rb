module Errorwatch
  module ControllerCapture
    def rescue_with_handler(exception, *args, **kwargs, &block)
      begin
        CaptureScope.capture(exception, context: {
          request_id: request.request_id, method: request.request_method, path: request.path
        })
      rescue StandardError => error
        Rails.logger.error("Errorwatch controller capture failed: #{error.class}")
      end
      super
    end
  end
end
