defmodule Mix.Tasks.Family.Device do
  use Mix.Task
  @shortdoc "Assign a device: mix family.device SLUG MEMBER ROLE PLATFORM DEVICE TIMEZONE"
  def run([slug, member, role, platform, device, timezone]) do
    Mix.Task.run("app.start")

    case Family.Households.provision(%{
           slug: slug,
           member: member,
           role: role,
           platform: platform,
           device: device,
           timezone: timezone
         }) do
      {:ok, result} ->
        Mix.shell().info(Jason.encode!(%{device_id: result.device.id, token: result.token}))

        Mix.shell().error(
          "Private ingestion credential. Save securely; rerunning this command rotates it."
        )

      {:error, reason} ->
        Mix.raise("Provisioning failed: #{reason}")
    end
  end

  def run(_),
    do: Mix.raise("Usage: mix family.device SLUG MEMBER ROLE PLATFORM DEVICE IANA_TIMEZONE")
end

defmodule Mix.Tasks.Family.Revoke do
  use Mix.Task
  @shortdoc "Revoke ingestion access: mix family.revoke DEVICE_ID"
  def run([id]) do
    Mix.Task.run("app.start")

    case Integer.parse(id) do
      {value, ""} when value > 0 ->
        {count, _} = Family.Ingestion.revoke(value)
        Mix.shell().info("Revoked #{count} device token(s); existing usage remains.")

      _ ->
        Mix.raise("Supply a positive device ID")
    end
  end

  def run(_), do: Mix.raise("Usage: mix family.revoke DEVICE_ID")
end
