defmodule Family.LoginSession do
  use Ecto.Schema
  @primary_key {:token_hash, :binary, autogenerate: false}
  schema "profile_sessions" do
    belongs_to :member, Family.Member
    field :expires_at, :utc_datetime_usec
  end
end
