defmodule Family.Repo do
  use Ecto.Repo,
    otp_app: :family_dashboard,
    adapter: Ecto.Adapters.Postgres
end
