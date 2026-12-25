module Errorwatch
  module CableCapture
    def perform_action(*args, &block)
      errorwatch_capture { super }
    end

    def subscribe_to_channel(*args, &block)
      errorwatch_capture { super }
    end

    def unsubscribe_from_channel(*args, &block)
      errorwatch_capture { super }
    end

    def rescue_with_handler(exception, *args, **kwargs, &block)
      CaptureScope.capture(exception, context: { channel_class: self.class.name })
      super
    end

    private

    def errorwatch_capture
      CaptureScope.with_scope do
        yield
      rescue Exception => exception
        CaptureScope.capture(exception, context: { channel_class: self.class.name })
        raise
      end
    end
  end

  module CableConnectionCapture
    def dispatch_websocket_message(*args, &block)
      errorwatch_capture { super }
    end

    def handle_channel_command(*args, &block)
      errorwatch_capture { super }
    end

    def rescue_with_handler(exception, *args, **kwargs, &block)
      CaptureScope.capture(exception, context: { connection_class: self.class.name })
      super
    end

    private

    def handle_open(*args, &block)
      errorwatch_capture { super }
    end

    def handle_close(*args, &block)
      errorwatch_capture { super }
    end

    def errorwatch_capture
      CaptureScope.with_scope do
        yield
      rescue Exception => exception
        CaptureScope.capture(exception, context: { connection_class: self.class.name })
        raise
      end
    end
  end
end
