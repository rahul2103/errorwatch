# Errorwatch

Errorwatch 1.0.0 is a self-hosted Rails error tracker that stores issues and
occurrences in the host application's database. See the [changelog](CHANGELOG.md)
for release notes.

It requires Ruby 3.2 or newer. The gem declares support for Rails 5 through 8,
but the capture integrations have currently been tested only with Rails 8.1.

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

Configure dashboard authorization in `config/initializers/errorwatch.rb`:

```ruby
Errorwatch.configure do |config|
  config.dashboard_authorization = ->(controller, _request) {
    controller.respond_to?(:current_user) && controller.current_user&.admin?
  }
end
```

Mount the engine in `config/routes.rb`:

```ruby
mount Errorwatch::Engine => "/errorwatch"
```

Open `/errorwatch` in the host application. The dashboard is denied by default;
the authorization callback must return `true` to allow access.
Its isolated layout loads the Inter font from Google Fonts, with system fonts
as a fallback if the CDN is unavailable.

The issue list uses Ransack to search exception classes, environments,
fingerprints, occurrence messages and request paths. It also supports exact
environment and status filters.

Issue details show the latest retained occurrence by default. Use Newer and
Older to browse individual occurrences without loading every backtrace at once.
Client information and additional context appear in the sidebar. Long
backtraces have an expandable preview. The total occurrence count includes
details removed by retention.

## Error capture

Errorwatch attempts to capture:

- Request and controller exceptions, including controller `rescue_from` handlers.
- Active Job execution and enqueue exceptions, including `rescue_from`,
  retries and discards. Each retry attempt is a separate occurrence.
- Action Mailer processing and delivery exceptions, including `rescue_from`.
- Action Cable channel actions, subscription callbacks and connection callbacks.
- Errors reported through `Rails.error` when the Rails error reporter is available.

Rack exceptions and unmatched routes are also reported. A 404 without a matched
controller is treated as an unmatched route; other Rack applications may also
return such 404s. Errorwatch does not change Rails responses, handlers, retries,
or exception propagation. Its own worker failures are logged rather than
captured recursively.

### Manual capture

Report exceptions rescued by your own Ruby code, or errors from workers that do
not use Active Job:

```ruby
begin
  run_import
rescue StandardError => error
  Errorwatch.capture_exception(error, context: { component: "import" })
  raise
end

Errorwatch.capture_message("Import failed", context: { component: "import" })
```

`Rails.error.report(error)` is also captured when the Rails error reporter is
available. A capture is queued for processing; it is not confirmation that the
occurrence has been stored.

### Limitations

Ordinary Ruby exceptions swallowed by application code are not automatically
observable. Direct non-Active-Job workers need explicit reporting.
Coverage cannot be guaranteed for errors before initialization, early boot
failures, process termination, native crashes, or queue/database outages.
Capture uses Active Job and is not guaranteed delivery. Configure the host's
queue adapter and run its workers as required by that adapter. Errorwatch uses
the default queue.

### Privacy

Automatic hooks do not include mail bodies, mailer arguments, job arguments,
Cable payloads, or Rails error-reporter context. Request captures include the
client IP address and user-agent by default; the displayed operating system is
an estimate from the user-agent and may be inaccurate or spoofed. Rails'
`remote_ip` relies on correct trusted-proxy configuration. IP addresses,
user-agents, exception messages, backtraces, request paths, and explicitly
supplied context can contain sensitive data. Review retention, authorization,
redaction, and queue adapter logs before use. Rails parameter filtering is not
automatically applied to Errorwatch's explicit context.

## Configuration and retention

Capturing is enabled by default. Occurrences default to 30 days. These settings
can be changed in the initializer:

```ruby
Errorwatch.configure do |config|
  config.capture_enabled = true
  config.capture_client_info = true # Set to false to disable automatic IP and user-agent collection.
  config.retention_days = 30
  config.redaction_patterns = [/token=\S+/i]
end
```

Redaction patterns are applied to captured text, not to Rails request parameters
as a whole. Avoid including secrets or sensitive data in messages and context.

Schedule the cleanup task to remove expired occurrences:

```sh
bin/rails errorwatch:cleanup
```

Issue records and lifetime summaries are retained when occurrence details expire.

## Testing

Run the gem specs from the gem directory:

```sh
bundle exec rspec
```

The gem suite uses its own minimal Rails application and in-memory SQLite
database to test capture and the dashboard. It does not require the separate
host application. RSpec prints Ruby line coverage by file and writes a detailed
report to `coverage/index.html`; GitHub Actions also uploads that report.
Coverage excludes ERB and JavaScript. Installing the gem does not automatically
run its specs. The version file may show as uncovered because Bundler loads it
before coverage starts.

Run the host application's smoke tests from its directory to check the local
integration:

```sh
bin/rails test
```
