import Config

config :family_dashboard, Family.Repo,
  database: "family_test",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10

config :family_dashboard, FamilyWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: String.duplicate("test-only-", 8),
  server: false

config :family_dashboard, dashboard_password: "test-password", family_slug: "test"
config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
config :phoenix_live_view, enable_expensive_runtime_checks: true
