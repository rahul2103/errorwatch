# frozen_string_literal: true

require_relative "errorwatch/version"
require "securerandom"
require "json"
require "ransack"

module Errorwatch
  class << self
    attr_writer :configuration

    def configuration
      @configuration ||= Configuration.new
    end

    def configure
      yield configuration
    end

    def capture_exception(exception, context: {})
      Capture.call(exception: exception, context: context)
    end

    def capture_message(message, context: {})
      Capture.call(message: message, context: context)
    end
  end
end

require_relative "errorwatch/configuration"
require_relative "errorwatch/capture"
require_relative "errorwatch/capture_scope"
require_relative "errorwatch/capture_processor"
require_relative "errorwatch/controller_capture"
require_relative "errorwatch/job_capture"
require_relative "errorwatch/mailer_capture"
require_relative "errorwatch/cable_capture"
require_relative "errorwatch/rack_middleware"
require_relative "errorwatch/engine"
require_relative "errorwatch/railtie"
