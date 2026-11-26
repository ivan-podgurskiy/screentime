defmodule Family.HouseholdsTest do
  use Family.DataCase
  alias Family.{Households, Ingestion, Repo, Device, UsageSession}

  test "provisioning is explicit and repeat provisioning rotates one device token" do
    args = %{
      slug: "home",
      member: "Emma",
      platform: "iphone",
      device: "Emma's iPhone",
      timezone: "Europe/Istanbul"
    }

    assert {:ok, first} = Households.provision(args)
    assert Ingestion.authenticate(first.token).id == first.device.id
    assert {:ok, second} = Households.provision(args)
    assert second.device.id == first.device.id
    assert Ingestion.authenticate(first.token) == nil
    assert Ingestion.authenticate(second.token)
    assert Repo.aggregate(Device, :count) == 1
  end

  test "member roles are explicitly recorded during provisioning" do
    assert {:ok, result} =
             Households.provision(%{
               slug: "home",
               member: "Alex",
               role: "parent",
               platform: "mac",
               device: "Mac",
               timezone: "UTC"
             })

    assert Repo.get!(Family.Member, result.device.member_id).role == "parent"
  end

  test "invalid timezone and platform create nothing" do
    for invalid <- [
          %{timezone: "Invalid/Zone"},
          %{platform: "tv"},
          %{slug: "../bad"},
          %{member: ""}
        ] do
      args =
        Map.merge(
          %{slug: "home", member: "Emma", platform: "mac", device: "Mac", timezone: "UTC"},
          invalid
        )

      assert {:error, _} = Households.provision(args)
    end

    assert Repo.aggregate(Device, :count) == 0
  end

  test "demo seed is deterministic, idempotent and cannot receive collector data" do
    assert :ok = Households.seed_demo(~D[2026-11-26])
    count = Repo.aggregate(UsageSession, :count)
    assert count > 100
    assert :ok = Households.seed_demo(~D[2026-11-26])
    assert Repo.aggregate(UsageSession, :count) == count
    assert Repo.all(Device) |> Enum.all?(&is_nil(&1.token_hash))

    assert {:error, _} =
             Households.provision(%{
               slug: "demo",
               member: "Emma",
               device: "Mac",
               platform: "mac",
               timezone: "Europe/Istanbul"
             })
  end

  test "token provisioning cannot change an existing member role" do
    args = %{
      slug: "home",
      member: "Emma",
      role: "child",
      platform: "mac",
      device: "Mac",
      timezone: "UTC"
    }

    assert {:ok, first} = Households.provision(args)
    assert {:error, :role_mismatch} = Households.provision(%{args | role: "parent"})
    assert Ingestion.authenticate(first.token)
    assert Repo.get!(Family.Member, first.device.member_id).role == "child"
  end
end
