module Errorwatch
  module JobCapture
    def self.internal?(job)
      job && job.class.ancestors.any? { |ancestor| ancestor.name == "Errorwatch::ProcessCaptureJob" }
    end

    def perform_now(*args, &block)
      CaptureScope.with_scope(isolate: true, suppress: JobCapture.internal?(self)) { super }
    end

    def rescue_with_handler(exception, *args, **kwargs, &block)
      begin
        attempt = respond_to?(:executions) ? executions : nil
        CaptureScope.capture(exception, context: { job_class: self.class.name, job_id: job_id, attempt: attempt })
      rescue StandardError => error
        Rails.logger.error("Errorwatch Active Job capture failed: #{error.class}")
      end
      super
    end
  end
end
