namespace :errorwatch do
  namespace :install do
    task :migrations do
      require "rails/generators"
      Rails::Generators.invoke("errorwatch:install", [], destination_root: Rails.root.to_s)
    end
  end

  desc "Remove occurrence details older than the configured retention period"
  task cleanup: :environment do
    cutoff = Time.current - Errorwatch.configuration.retention_days.days

    loop do
      ids = Errorwatch::Occurrence.where("occurred_at < ?", cutoff).limit(1000).pluck(:id)
      break if ids.empty?

      Errorwatch::Occurrence.where(id: ids).delete_all
    end
  end
end
