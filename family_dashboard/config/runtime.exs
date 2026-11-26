import Config

config :family_dashboard, Family.Repo,
  hostname: System.get_env("PGHOST", "127.0.0.1"),
  port: String.to_integer(System.get_env("PGPORT", "55432")),
  username: System.get_env("PGUSER", "family"),
  password: System.get_env("PGPASSWORD", "family-local"),
  database:
    if(config_env() == :test, do: "family_test", else: System.get_env("PGDATABASE", "family")),
  pool_size: 10

if config_env() != :test do
  config :family_dashboard,
    family_slug: System.get_env("FAMILY_SLUG", "demo"),
    profile_bootstrap_password: System.get_env("PROFILE_BOOTSTRAP_PASSWORD")

  config :family_dashboard, FamilyWeb.Endpoint,
    secret_key_base: System.fetch_env!("SECRET_KEY_BASE")
end

if config_env() == :prod do
  config :family_dashboard, FamilyWeb.Endpoint,
    http: [ip: {0, 0, 0, 0}, port: 4000],
    server: true,
    check_origin:
      String.split(
        System.get_env("ALLOWED_ORIGINS", "http://localhost:4000,http://127.0.0.1:4000"),
        ","
      ),
    secret_key_base: System.fetch_env!("SECRET_KEY_BASE")
end
