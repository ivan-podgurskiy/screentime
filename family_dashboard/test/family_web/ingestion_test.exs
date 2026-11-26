defmodule FamilyWeb.IngestionTest do
  use FamilyWeb.ConnCase
  import Family.Fixtures
  alias Family.{Repo, UsageSession, Analytics}

  setup do
    family = household()
    child = member(family)
    {device, token} = device(child)
    %{family: family, child: child, device: device, token: token}
  end

  defp send_batch(conn, token, body) do
    conn |> put_req_header("authorization", "Bearer #{token}") |> post("/api/v1/sessions", body)
  end

  test "requires a device token", %{conn: conn} do
    assert conn |> post("/api/v1/sessions", batch()) |> json_response(401)
    assert Repo.aggregate(UsageSession, :count) == 0
  end

  test "replay updates corrected intervals instead of duplicating", %{conn: conn, token: token} do
    assert send_batch(conn, token, batch()) |> json_response(200) == %{"accepted" => 1}

    assert send_batch(recycle(conn), token, batch(%{"ended_at" => "2026-11-26T12:00:00Z"}))
           |> json_response(200)

    assert Repo.aggregate(UsageSession, :count) == 1

    assert DateTime.to_unix(Repo.one!(UsageSession).ended_at) ==
             DateTime.to_unix(~U[2026-11-26 12:00:00Z])
  end

  test "payload cannot override ownership", %{conn: conn, token: token, device: device} do
    other = household("other") |> member("Other child")
    {other_device, _} = device(other)

    body =
      batch(%{
        "device_id" => other_device.id,
        "member_id" => other.id,
        "family_id" => other.family_id
      })

    assert send_batch(conn, token, body) |> json_response(200)
    assert Repo.one!(UsageSession).device_id == device.id

    assert Analytics.report(Family.Scope.for_member(other), %{
             from: ~D[2026-11-26],
             to: ~D[2026-11-26]
           }).device_seconds ==
             0
  end

  test "invalid session rolls back the complete batch", %{conn: conn, token: token} do
    good = hd(batch()["sessions"])
    invalid = Map.merge(good, %{"external_key" => "bad", "ended_at" => "2026-11-26T09:00:00Z"})
    assert send_batch(conn, token, %{"sessions" => [good, invalid]}) |> json_response(422)
    assert Repo.aggregate(UsageSession, :count) == 0
  end

  test "rejects naive times, malformed shapes and oversized batches", %{conn: conn, token: token} do
    for body <- [
          batch(%{"started_at" => "2026-11-26T10:00:00"}),
          %{"sessions" => "invalid"},
          %{"sessions" => List.duplicate(hd(batch()["sessions"]), 1001)},
          %{"sessions" => [nil]}
        ] do
      assert send_batch(recycle(conn), token, body) |> json_response(422)
    end
  end

  test "collector intervals longer than 24 hours are ingested without blocking later rows", %{
    conn: conn,
    token: token,
    family: family
  } do
    long =
      hd(
        batch(%{"started_at" => "2026-11-25T23:30:00Z", "ended_at" => "2026-11-27T00:30:00Z"})[
          "sessions"
        ]
      )

    later =
      hd(
        batch(%{
          "external_key" => "later",
          "started_at" => "2026-11-27T01:00:00Z",
          "ended_at" => "2026-11-27T01:10:00Z"
        })["sessions"]
      )

    assert send_batch(conn, token, %{"sessions" => [long, later]}) |> json_response(200)
    assert Repo.aggregate(UsageSession, :count) == 2

    report =
      Analytics.report(
        Family.Scope.for_member(Repo.get_by!(Family.Member, family_id: family.id)),
        %{from: ~D[2026-11-26], to: ~D[2026-11-26]}
      )

    assert report.device_seconds == 86400
  end

  test "revoked token is rejected", %{conn: conn, token: token, device: device} do
    device |> Ecto.Changeset.change(token_hash: nil) |> Repo.update!()
    assert send_batch(conn, token, batch()) |> json_response(401)
  end
end
