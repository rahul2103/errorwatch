# Errorwatch

Errorwatch is a self-hosted Rails error tracker that stores issues and occurrences in the host application's database.

## Installation

Add the gem to the host application's Gemfile:

```ruby
gem "errorwatch", path: "../gems/errorwatch"
```

Then run:

```sh
bundle install
bin/rails errorwatch:install:migrations
bin/rails db:migrate
```

Configure dashboard authorization and mount the engine:

```ruby
Errorwatch.configure do |config|
  config.dashboard_authorization = ->(controller, _request) {
    controller.respond_to?(:current_user) && controller.current_user&.admin?
  }
end

mount Errorwatch::Engine => "/errorwatch"
```

The dashboard is denied by default until authorization is configured.

## Capture

```ruby
Errorwatch.capture_exception(exception, context: { user_id: current_user&.id })
Errorwatch.capture_message("Import failed", context: { import_id: import.id })
```

Unhandled request and Active Job exceptions are captured automatically. Rescued
exceptions require an explicit capture call.

Rack escapes and unmatched routes are also reported. Capturing does not change
the original response or re-raise an exception that Rails would normally handle.

## Retention

Occurrences default to 30 days. Configure it and run cleanup:

```ruby
Errorwatch.configure { |config| config.retention_days = 30 }
```

```sh
bin/rails errorwatch:cleanup
```

Issue records and lifetime summaries are retained when occurrence details expire.
