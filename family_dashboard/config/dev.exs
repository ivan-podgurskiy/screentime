import Config

config :family_dashboard, FamilyWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4000],
  check_origin: ["//localhost:4000", "//127.0.0.1:4000"],
  code_reloader: true,
  debug_errors: true,
  secret_key_base: String.duplicate("local-development-only-", 4)

config :family_dashboard, Family.Repo, show_sensitive_data_on_connection_error: false
