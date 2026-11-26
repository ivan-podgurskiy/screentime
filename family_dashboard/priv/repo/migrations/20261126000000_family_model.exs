defmodule Family.Repo.Migrations.FamilyModel do
  use Ecto.Migration

  def change do
    create table(:families) do
      add :name, :text, null: false
      add :slug, :text, null: false
      add :timezone, :text, null: false, default: "UTC"
      add :demo, :boolean, null: false, default: false
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:families, [:slug])

    create table(:members) do
      add :family_id, references(:families, on_delete: :delete_all), null: false
      add :name, :text, null: false
      add :role, :text, null: false, default: "child"
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:members, [:family_id, :name])
    create constraint(:members, :valid_role, check: "role IN ('child', 'parent')")

    create table(:devices) do
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :name, :text, null: false
      add :platform, :text, null: false
      add :token_hash, :binary
      add :last_ingested_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:devices, [:token_hash])
    create index(:devices, [:member_id])

    create constraint(:devices, :valid_platform,
             check: "platform IN ('mac', 'iphone', 'ipad', 'unknown')"
           )

    create table(:applications) do
      add :family_id, references(:families, on_delete: :delete_all), null: false
      add :bundle_id, :text, null: false
      add :name, :text, null: false
      add :category, :text, null: false
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:applications, [:family_id, :bundle_id])

    create table(:usage_sessions) do
      add :device_id, references(:devices, on_delete: :delete_all), null: false
      add :application_id, references(:applications, on_delete: :delete_all), null: false
      add :external_key, :text, null: false
      add :started_at, :utc_datetime_usec, null: false
      add :ended_at, :utc_datetime_usec, null: false
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:usage_sessions, [:device_id, :external_key])
    create index(:usage_sessions, [:device_id, :started_at, :ended_at])

    create constraint(:usage_sessions, :valid_interval,
             check: "ended_at > started_at AND ended_at <= started_at + interval '24 hours'"
           )
  end
end
