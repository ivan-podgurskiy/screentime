defmodule Family.ScopeTest do
  use Family.DataCase
  import Family.Fixtures
  alias Family.{Scope, Analytics, Ingestion, Repo}

  setup do
    family = household()

    actors =
      for {name, role} <- [
            {"Alex", "parent"},
            {"Emma", "child"},
            {"Noah", "child"},
            {"Sam", "parent"}
          ],
          into: %{} do
        actor = Repo.insert!(%Family.Member{family_id: family.id, name: name, role: role})
        {device, token} = device(actor, "#{name} device")

        assert {:ok, 1} =
                 Ingestion.ingest(
                   Ingestion.authenticate(token),
                   batch(%{"bundle_id" => "private.#{name}", "title" => "#{name} application"})
                 )

        {name, %{member: actor, device: device}}
      end

    %{actors: actors, filters: %{from: ~D[2026-11-26], to: ~D[2026-11-26]}}
  end

  test "adult sees self and children, excluding another adult", %{
    actors: actors,
    filters: filters
  } do
    scope = Scope.for_member(actors["Alex"].member)
    options = Analytics.options(scope)
    assert Enum.map(options.members, & &1.name) |> Enum.sort() == ["Alex", "Emma", "Noah"]

    assert Enum.map(options.apps, & &1.name) |> Enum.sort() == [
             "Alex application",
             "Emma application",
             "Noah application"
           ]

    assert Analytics.report(scope, filters).device_seconds == 10800

    assert Analytics.report(scope, Map.put(filters, :member_id, actors["Sam"].member.id)).device_seconds ==
             0
  end

  test "child can query only own sessions, devices and app inventory", %{
    actors: actors,
    filters: filters
  } do
    scope = Scope.for_member(actors["Emma"].member)
    assert Enum.map(Analytics.options(scope).members, & &1.name) == ["Emma"]
    assert Enum.map(Analytics.options(scope).apps, & &1.name) == ["Emma application"]
    assert Enum.map(Analytics.options(scope).devices, & &1.id) == [actors["Emma"].device.id]
    assert Analytics.report(scope, filters).device_seconds == 3600

    assert Analytics.report(scope, Map.put(filters, :device_id, actors["Noah"].device.id)).session_count ==
             0

    assert Analytics.report(scope, Map.put(filters, :member_id, actors["Alex"].member.id)).session_count ==
             0
  end

  test "a matching child role in another family grants no access", %{
    actors: actors,
    filters: filters
  } do
    foreign = household("foreign") |> member("Foreign child")
    {_, token} = device(foreign)

    Ingestion.ingest(
      Ingestion.authenticate(token),
      batch(%{"bundle_id" => "foreign.only", "title" => "Foreign app"})
    )

    scope = Scope.for_member(actors["Alex"].member)
    refute Enum.any?(Analytics.options(scope).members, &(&1.id == foreign.id))
    assert Analytics.report(scope, Map.put(filters, :member_id, foreign.id)).session_count == 0
  end
end
