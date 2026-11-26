defmodule Family.Repo.Migrations.AcceptUpstreamIntervals do
  use Ecto.Migration

  def up do
    drop constraint(:usage_sessions, :valid_interval)
    create constraint(:usage_sessions, :valid_interval, check: "ended_at > started_at")
  end

  def down do
    raise "Cannot reintroduce a duration cap without rejecting valid upstream intervals"
  end
end
