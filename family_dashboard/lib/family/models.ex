defmodule Family.Household do
  use Ecto.Schema

  schema "families" do
    field :name, :string
    field :slug, :string
    field :timezone, :string, default: "UTC"
    field :demo, :boolean, default: false
    field :profiles_initialized_at, :utc_datetime_usec
    has_many :members, Family.Member, foreign_key: :family_id
    timestamps(type: :utc_datetime_usec)
  end
end

defmodule Family.Member do
  use Ecto.Schema

  schema "members" do
    field :name, :string
    field :role, :string, default: "child"
    field :password_hash, :binary, redact: true
    field :auth_version, :integer, default: 1
    belongs_to :family, Family.Household
    has_many :devices, Family.Device
    timestamps(type: :utc_datetime_usec)
  end
end

defmodule Family.Device do
  use Ecto.Schema

  schema "devices" do
    field :name, :string
    field :platform, :string
    field :token_hash, :binary, redact: true
    field :last_ingested_at, :utc_datetime_usec
    belongs_to :member, Family.Member
    timestamps(type: :utc_datetime_usec)
  end
end

defmodule Family.App do
  use Ecto.Schema

  schema "applications" do
    field :bundle_id, :string
    field :name, :string
    field :category, :string
    belongs_to :family, Family.Household
    timestamps(type: :utc_datetime_usec)
  end
end

defmodule Family.UsageSession do
  use Ecto.Schema

  schema "usage_sessions" do
    field :external_key, :string
    field :started_at, :utc_datetime_usec
    field :ended_at, :utc_datetime_usec
    belongs_to :device, Family.Device
    belongs_to :application, Family.App
    timestamps(type: :utc_datetime_usec)
  end
end
