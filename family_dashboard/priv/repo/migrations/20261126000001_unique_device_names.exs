defmodule Family.Repo.Migrations.UniqueDeviceNames do
  use Ecto.Migration
  def change, do: create(unique_index(:devices, [:member_id, :name]))
end
