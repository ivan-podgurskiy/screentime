defmodule Family.Ingestion do
  @moduledoc "Device-scoped, transactional and idempotent collector ingestion."
  import Ecto.Query
  alias Family.{Repo, Device, App, UsageSession}

  def authenticate(token) when is_binary(token) and byte_size(token) in 32..256 do
    Repo.get_by(Device, token_hash: :crypto.hash(:sha256, token)) |> Repo.preload(member: :family)
  end

  def authenticate(_), do: nil

  def ingest(%Device{member: %{family: %{demo: true}}}, _), do: {:error, :demo_read_only}

  def ingest(%Device{} = device, %{"sessions" => sessions})
      when is_list(sessions) and length(sessions) in 1..1000 do
    result =
      Repo.transaction(fn ->
        Enum.each(sessions, fn row ->
          case validate(row) do
            {:ok, fields} -> upsert(device, fields)
            :error -> Repo.rollback(:invalid_session)
          end
        end)

        device |> Ecto.Changeset.change(last_ingested_at: DateTime.utc_now()) |> Repo.update!()
        length(sessions)
      end)

    if match?({:ok, _}, result),
      do:
        Phoenix.PubSub.broadcast(
          Family.PubSub,
          "family:#{device.member.family_id}",
          :usage_updated
        )

    if match?({:ok, _}, result),
      do:
        Phoenix.PubSub.broadcast(
          Family.PubSub,
          "member:#{device.member_id}:usage",
          :usage_updated
        )

    result
  end

  def ingest(_, _), do: {:error, :invalid_batch}

  defp validate(row) when is_map(row) do
    with true <-
           Enum.all?(
             ["external_key", "bundle_id", "title", "category", "started_at", "ended_at"],
             fn key ->
               value = row[key]
               is_binary(value) and byte_size(value) in 1..255 and String.trim(value) != ""
             end
           ),
         {:ok, start, _} <- DateTime.from_iso8601(row["started_at"]),
         {:ok, finish, _} <- DateTime.from_iso8601(row["ended_at"]),
         duration = DateTime.diff(finish, start, :microsecond),
         true <- duration > 0 and start.year >= 1 and finish.year <= 9999 do
      {:ok,
       %{
         external_key: row["external_key"],
         bundle_id: row["bundle_id"],
         name: row["title"],
         category: row["category"],
         started_at: usec(start),
         ended_at: usec(finish)
       }}
    else
      _ -> :error
    end
  end

  defp validate(_), do: :error

  defp usec(dt), do: %{dt | microsecond: {elem(dt.microsecond, 0), 6}}

  defp upsert(device, fields) do
    app =
      Repo.insert!(
        %App{
          family_id: device.member.family_id,
          bundle_id: fields.bundle_id,
          name: fields.name,
          category: fields.category
        },
        conflict_target: [:family_id, :bundle_id],
        on_conflict: {:replace, [:name, :category, :updated_at]},
        returning: true
      )

    Repo.insert!(
      %UsageSession{
        device_id: device.id,
        application_id: app.id,
        external_key: fields.external_key,
        started_at: fields.started_at,
        ended_at: fields.ended_at
      },
      conflict_target: [:device_id, :external_key],
      on_conflict: {:replace, [:application_id, :started_at, :ended_at, :updated_at]}
    )
  end

  def revoke(device_id) do
    from(d in Device, where: d.id == ^device_id) |> Repo.update_all(set: [token_hash: nil])
  end
end
