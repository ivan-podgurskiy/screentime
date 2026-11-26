defmodule Family.Repo.Migrations.AddMemberProfileCredentials do
  use Ecto.Migration

  def change do
    alter table(:members) do
      add :password_hash, :binary
      add :auth_version, :integer, null: false, default: 1
    end

    alter table(:families) do
      add :profiles_initialized_at, :utc_datetime_usec
    end
  end
end
