module Errorwatch
  class ProcessCaptureJob < ActiveJob::Base
    queue_as :default

    retry_on ActiveRecord::StatementInvalid, wait: :polynomially_longer, attempts: 3
    retry_on ActiveRecord::ConnectionNotEstablished, wait: :polynomially_longer, attempts: 3

    def perform(snapshot)
      CaptureProcessor.call(snapshot)
    rescue StandardError => error
      Rails.logger.error("Errorwatch worker failed: #{error.class}")
      raise
    end
  end
end
