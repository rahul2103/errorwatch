module Errorwatch
  class Railtie < ::Rails::Railtie
    initializer "errorwatch.middleware" do |app|
      app.middleware.insert_before 0, Errorwatch::RackMiddleware
    end

    initializer "errorwatch.request_capture" do
      ActiveSupport::Notifications.subscribe("process_action.action_controller") do |_name, _start, _finish, _id, payload|
        exception = payload[:exception_object]
        exception ||= payload[:exception]&.first
        next unless exception.is_a?(Exception)

        request = payload[:request]
        context = request ? { request_id: request.request_id, method: request.method, path: request.path } : {}
        capture_id = request&.env&.[]("errorwatch.capture_id")
        Capture.call(exception: exception, context: context, capture_id: capture_id)
      rescue StandardError => error
        Rails.logger.error("Errorwatch request capture failed: #{error.class}")
      end
    end

    initializer "errorwatch.active_job_capture" do
      ActiveSupport::Notifications.subscribe(/perform\.active_job/) do |_name, _start, _finish, _id, payload|
        exception = payload[:exception_object]
        exception ||= payload[:exception]&.first
        next unless exception.is_a?(Exception)

        job = payload[:job]
        attempt = job.respond_to?(:executions) ? job.executions : nil
        capture_id = job.respond_to?(:job_id) ? "#{job.job_id}:#{attempt}" : nil
        Capture.call(
          exception: exception,
          context: { job_class: job&.class&.name, job_id: job&.job_id, attempt: attempt },
          capture_id: capture_id
        )
      rescue StandardError => error
        Rails.logger.error("Errorwatch Active Job capture failed: #{error.class}")
      end
    end
  end
end
