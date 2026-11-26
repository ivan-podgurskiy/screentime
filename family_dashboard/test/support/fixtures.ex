defmodule Family.Fixtures do
  alias Family.{Repo, Household, Member, Device}

  def household(slug \\ "test", timezone \\ "UTC") do
    Repo.insert!(%Household{name: "Test family", slug: slug, timezone: timezone})
  end

  def member(family, name \\ "Alex") do
    Repo.insert!(%Member{family_id: family.id, name: name, role: "child"})
  end

  def device(member, name \\ "Alex's Mac") do
    token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

    device =
      Repo.insert!(%Device{
        member_id: member.id,
        name: name,
        platform: "mac",
        token_hash: :crypto.hash(:sha256, token)
      })

    {device, token}
  end

  def batch(overrides \\ %{}) do
    %{
      "sessions" => [
        Map.merge(
          %{
            "external_key" => "event-1",
            "bundle_id" => "com.apple.Safari",
            "title" => "Safari",
            "category" => "Browser",
            "started_at" => "2026-11-26T10:00:00Z",
            "ended_at" => "2026-11-26T11:00:00Z"
          },
          overrides
        )
      ]
    }
  end
end
