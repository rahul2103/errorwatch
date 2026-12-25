# frozen_string_literal: true

require "rails/generators"

module Errorwatch
  module Generators
    class InstallGenerator < Rails::Generators::Base
      def add_route
        routes = File.read(File.join(destination_root, "config/routes.rb"))
        if routes.match?(/^\s*mount\s*\(?\s*Errorwatch::Engine\b/)
          say_status :skip, "Errorwatch is already mounted", :yellow
        elsif routes.match?(/^[ \t]*(?!#)[^\n]+\.routes\.draw do[ \t]*\n/)
          route 'mount Errorwatch::Engine => "/errorwatch"'
        else
          raise "Could not find a routes.draw block in config/routes.rb; mount Errorwatch::Engine manually."
        end
      end

      def create_initializer
        path = "config/initializers/errorwatch.rb"
        if File.exist?(File.join(destination_root, path))
          say_status :skip, "#{path} already exists", :yellow
        else
          create_file path, <<~RUBY
            Errorwatch.configure do |config|
              config.dashboard_authorization = ->(_controller, _request) { true }
            end
          RUBY
        end
      end
    end
  end
end
