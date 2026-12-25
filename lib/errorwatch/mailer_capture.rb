module Errorwatch
  module MailerCapture
    def process(*args, **kwargs, &block)
      CaptureScope.with_scope { super }
    end

    def handle_exceptions(*args, &block)
      CaptureScope.with_scope { super }
    end

    def rescue_with_handler(exception, *args, **kwargs, &block)
      CaptureScope.capture(exception, context: { mailer_class: self.class.name })
      super
    end
  end
end
