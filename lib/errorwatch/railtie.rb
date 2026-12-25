module Errorwatch
  class ErrorSubscriber
    def report(error, handled:, severity:, context:, source: nil, **)
      CaptureScope.capture(error, context: { source: "rails_error_reporter", severity: severity })
    end
  end

  class Railtie < ::Rails::Railtie
    initializer "errorwatch.middleware" do |app|
      app.middleware.insert_before 0, Errorwatch::RackMiddleware
    end

    initializer "errorwatch.capture_hooks" do
      ActiveSupport.on_load(:action_controller) { prepend Errorwatch::ControllerCapture }
      ActiveSupport.on_load(:active_job) { prepend Errorwatch::JobCapture }
      ActiveSupport.on_load(:action_mailer) { prepend Errorwatch::MailerCapture }
      ActiveSupport.on_load(:action_cable_channel) { prepend Errorwatch::CableCapture }
      ActiveSupport.on_load(:action_cable_connection) { prepend Errorwatch::CableConnectionCapture }

      ActiveSupport::Notifications.subscribe("process_action.action_controller") do |_name, _start, _finish, _id, payload|
        exception = payload[:exception_object]
        next unless exception.is_a?(Exception)

        request = payload[:request]
        context = request ? { request_id: request.request_id, method: request.request_method, path: request.path } : {}
        CaptureScope.capture(exception, context: context)
      rescue StandardError => error
        Rails.logger.error("Errorwatch request capture failed: #{error.class}")
      end

      ActiveSupport::Notifications.subscribe(/\A(?:perform|enqueue|enqueue_at|enqueue_retry|retry_stopped|discard)\.active_job\z/) do |name, _start, _finish, _id, payload|
        job = payload[:job]
        next if JobCapture.internal?(job)
        exception = payload[:exception_object] || payload[:error]
        if !exception && %w[enqueue.active_job enqueue_at.active_job].include?(name) &&
            job.respond_to?(:enqueue_error) && job.respond_to?(:successfully_enqueued?)
          exception = job.enqueue_error unless job.successfully_enqueued?
        end
        next unless exception.is_a?(Exception)

        attempt = job.respond_to?(:executions) ? job.executions : nil
        CaptureScope.capture(exception, context: {
          job_class: job&.class&.name, job_id: job&.job_id, attempt: attempt
        })
      rescue StandardError => error
        Rails.logger.error("Errorwatch Active Job capture failed: #{error.class}")
      end

      ActiveSupport::Notifications.subscribe(/\A(?:process|deliver)\.action_mailer\z/) do |_name, _start, _finish, _id, payload|
        exception = payload[:exception_object]
        CaptureScope.capture(exception, context: { source: "action_mailer" }) if exception.is_a?(Exception)
      end

      if ActiveSupport.respond_to?(:error_reporter)
        ActiveSupport.error_reporter.subscribe(ErrorSubscriber.new)
      end
    end
  end
end
