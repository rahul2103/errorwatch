module Errorwatch
  class ApplicationController < ActionController::Base
    layout "errorwatch/application"
    protect_from_forgery with: :exception

    before_action :authorize_dashboard

    private

    def authorize_dashboard
      policy = Errorwatch.configuration.dashboard_authorization
      authorized = policy && policy.call(self, request) == true
      head :forbidden unless authorized
    rescue StandardError => error
      Rails.logger.error("Errorwatch dashboard authorization failed: #{error.class}")
      head :forbidden
    end
  end
end
