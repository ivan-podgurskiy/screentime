defmodule Family.Release do
  @moduledoc "Operations available without Mix in the Docker release."
  def migrate do
    Application.load(:family_dashboard)

    for repo <- Application.fetch_env!(:family_dashboard, :ecto_repos) do
      {:ok, _, _} =
        Ecto.Migrator.with_repo(repo, fn repo ->
          Ecto.Migrator.run(repo, :up, all: true)
          Family.Accounts.bootstrap()
        end)
    end
  end

  def provision([slug, member, role, platform, device, timezone]) do
    case Family.Households.provision(%{
           slug: slug,
           member: member,
           role: role,
           platform: platform,
           device: device,
           timezone: timezone
         }) do
      {:ok, result} -> IO.puts(Jason.encode!(%{device_id: result.device.id, token: result.token}))
      {:error, reason} -> raise "Provisioning failed: #{reason}"
    end
  end
end
