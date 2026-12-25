module Errorwatch
  class Configuration
    attr_accessor :dashboard_authorization,
                  :capture_enabled,
                  :retention_days,
                  :redaction_patterns,
                  :parameter_filters

    def initialize
      @dashboard_authorization = nil
      @capture_enabled = true
      @retention_days = 30
      @redaction_patterns = []
      @parameter_filters = []
    end
  end
end
