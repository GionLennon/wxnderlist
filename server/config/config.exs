# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

# Wxnderlist backups (Wx.Backup): a zip with its own extension, for uploads.
config :mime, :types, %{"application/vnd.wxnderlist.backup+zip" => ["wxbackup"]}

# Time zones (a person's "today" in their own zone): the tz package's
# database, compiled in (nothing is downloaded at runtime).
config :elixir, :time_zone_database, Tz.TimeZoneDatabase

config :wxnderlist,
  ecto_repos: [Wx.Repo],
  generators: [timestamp_type: :utc_datetime, binary_id: true]

# Configure the endpoint
config :wxnderlist, WxWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: WxWeb.ErrorHTML, json: WxWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Wx.PubSub,
  live_view: [signing_salt: "Kwy+rAZN"]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  wxnderlist: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.12",
  wxnderlist: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Values never written to logs (Phoenix hides "password" by default only).
config :phoenix, :filter_parameters, ["password", "token", "secret", "code", "link", "identity_token", "dev_password", "ticket", "state", "data"]

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

# ex_aws: region and HTTP client. Hosts and keys per environment (dev.exs, runtime.exs).
config :ex_aws, region: "us-east-1", json_codec: Jason, http_client: Wx.Storage.ReqClient

# Background jobs: reminder delivery, emails.
config :wxnderlist, Oban,
  repo: Wx.Repo,
  queues: [default: 2, reminders: 10, emails: 5],
  # Finished jobs are deleted after a week (longer than the hour push and email jobs look
  # back to stay unique). A job cut off by a crash or a deploy runs again an hour later;
  # email and push jobs older than a day give up instead (Wx.Notify.too_old?/1).
  pruner: [max_age: 7 * 24 * 60 * 60],
  lifeline: [rescue_after: :timer.hours(1)],
  plugins: [{Oban.Plugins.Cron, crontab: [{"17 * * * *", Wx.UploadSweeper}, {"43 4 * * *", Wx.Guests.Sweeper}, {"13 3 * * *", Wx.DeletedAtSweeper}]}]

config :swoosh, :api_client, Swoosh.ApiClient.Req
