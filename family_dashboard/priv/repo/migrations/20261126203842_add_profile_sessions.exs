defmodule Family.Repo.Migrations.AddProfileSessions do
  use Ecto.Migration

  def change do
    create table(:profile_sessions, primary_key: false) do
      add :token_hash, :binary, primary_key: true
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :expires_at, :utc_datetime_usec, null: false
    end

    create index(:profile_sessions, [:member_id])
    create index(:profile_sessions, [:expires_at])
  end
end
