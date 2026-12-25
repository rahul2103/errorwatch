module Errorwatch
  class Engine < ::Rails::Engine
    isolate_namespace Errorwatch

    rake_tasks do
      load File.expand_path("../../lib/tasks/errorwatch.rake", __dir__)
    end

  end
end
