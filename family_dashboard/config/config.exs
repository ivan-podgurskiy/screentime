import Config
config :family_dashboard, ecto_repos: [Family.Repo]

config :family_dashboard, FamilyWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [formats: [html: FamilyWeb.ErrorHTML, json: FamilyWeb.ErrorJSON], layout: false],
  pubsub_server: Family.PubSub,
  live_view: [signing_salt: "family-live"]

config :phoenix, :json_library, Jason
config :elixir, :time_zone_database, Tzdata.TimeZoneDatabase
config :tzdata, :autoupdate, :disabled
config :logger, :console, format: "$time $metadata[$level] $message\n", metadata: [:request_id]
config :phoenix, :filter_parameters, ["password", "token", "authorization", "sessions"]
import_config "#{config_env()}.exs"
