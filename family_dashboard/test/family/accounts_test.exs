defmodule Family.AccountsTest do
  use Family.DataCase
  import Family.Fixtures
  alias Family.{Accounts, Scope, Repo, Member}
  @password "a-long-personal-password"

  setup do
    family = household()

    adult =
      Repo.insert!(%Member{
        family_id: family.id,
        name: "Alex",
        role: "parent",
        password_hash: Accounts.hash_password("initial-personal-password")
      })

    %{family: family, adult: adult}
  end

  test "passwords are salted and login is bound to one profile and household", %{
    family: family,
    adult: adult
  } do
    assert {:ok, _} = Accounts.set_password(Scope.for_member(adult), adult.id, @password)
    updated = Repo.get!(Member, adult.id)
    refute updated.password_hash == @password
    assert Accounts.authenticate(family.slug, "Alex", @password).id == adult.id
    assert Accounts.authenticate(family.slug, "Alex", "wrong") == nil
    assert Accounts.authenticate("foreign", "Alex", @password) == nil
    assert Accounts.authenticate(family.slug, "missing", @password) == nil
    refute Accounts.hash_password(@password) == Accounts.hash_password(@password)
  end

  test "adult creates child and adult accounts only inside their own family", %{
    family: family,
    adult: adult
  } do
    scope = Scope.for_member(adult)

    assert {:ok, child} =
             Accounts.create_profile(scope, %{
               "name" => "Emma",
               "role" => "child",
               "password" => @password,
               "family_id" => -1
             })

    assert child.family_id == family.id
    assert Accounts.authenticate(family.slug, "Emma", @password).role == "child"

    assert {:ok, parent} =
             Accounts.create_profile(scope, %{
               "name" => "Sam",
               "role" => "parent",
               "password" => @password
             })

    assert parent.role == "parent"
  end

  test "child cannot create profiles, change own role or reset someone else's password", %{
    family: family,
    adult: adult
  } do
    child = member(family, "Emma")
    sibling = member(family, "Noah")
    scope = Scope.for_member(child)

    assert {:error, :forbidden} =
             Accounts.create_profile(scope, %{
               "name" => "Intruder",
               "role" => "parent",
               "password" => @password
             })

    assert {:error, :forbidden} = Accounts.set_password(scope, adult.id, @password)
    assert {:error, :forbidden} = Accounts.set_password(scope, sibling.id, @password)
    assert {:ok, _} = Accounts.set_password(scope, child.id, @password)
    assert Repo.get!(Member, child.id).role == "child"
  end

  test "adult cannot reset another adult's password", %{family: family, adult: adult} do
    other = Repo.insert!(%Member{family_id: family.id, name: "Sam", role: "parent"})

    assert {:error, :forbidden} =
             Accounts.set_password(Scope.for_member(adult), other.id, @password)
  end

  test "password reset changes the session version; short passwords fail", %{adult: adult} do
    scope = Scope.for_member(adult)
    assert {:error, _} = Accounts.set_password(scope, adult.id, "short")
    assert {:ok, _} = Accounts.set_password(scope, adult.id, @password)
    assert Repo.get!(Member, adult.id).auth_version == adult.auth_version + 1
  end

  test "bootstrap initializes one adult once and never restores the shared password", %{
    family: family,
    adult: adult
  } do
    adult |> Ecto.Changeset.change(password_hash: nil) |> Repo.update!()
    assert :ok = Accounts.bootstrap(family.slug, @password)
    assert Accounts.authenticate(family.slug, adult.name, @password)

    assert {:ok, _} =
             Accounts.set_password(
               Scope.for_member(Repo.get!(Member, adult.id)),
               adult.id,
               "replacement-personal-password"
             )

    assert :ok = Accounts.bootstrap(family.slug, @password)
    assert Accounts.authenticate(family.slug, adult.name, @password) == nil
    assert Accounts.authenticate(family.slug, adult.name, "replacement-personal-password")
  end

  test "stale actor scope cannot mutate credentials or create profiles", %{adult: adult} do
    stale = Scope.for_member(adult)
    assert {:ok, _} = Accounts.set_password(stale, adult.id, @password)
    assert {:error, :forbidden} = Accounts.set_password(stale, adult.id, "another-long-password")

    assert {:error, :forbidden} =
             Accounts.create_profile(stale, %{
               "name" => "Intruder",
               "role" => "parent",
               "password" => @password
             })
  end

  test "operator can enroll an existing second adult without sharing its profile", %{
    family: family,
    adult: adult
  } do
    other = Repo.insert!(%Member{family_id: family.id, name: "Sam", role: "parent"})
    adult |> Ecto.Changeset.change(password_hash: nil) |> Repo.update!()
    assert :ok = Accounts.bootstrap(family.slug, @password)

    assert {:ok, _} =
             Accounts.enroll_profile(
               family.slug,
               other.name,
               "parent",
               "fresh-second-adult-password"
             )

    assert Accounts.authenticate(family.slug, "Sam", "fresh-second-adult-password").id == other.id
    refute Enum.any?(Scope.members(Scope.for_member(adult)), &(&1.id == other.id))
  end

  test "replacing a browser session revokes the old server credential", %{
    adult: adult,
    family: family
  } do
    assert {:ok, first} = Accounts.start_session(adult)
    child = member(family, "Emma")
    assert {:ok, child} = Accounts.enroll_profile(family.slug, child.name, "child", @password)
    assert {:ok, second} = Accounts.start_session(child, first)
    assert Accounts.session_active?(first) == false
    assert Accounts.session_active?(second)
  end

  test "default bootstrap never accepts the previous shared household credential", %{
    family: family,
    adult: adult
  } do
    adult |> Ecto.Changeset.change(password_hash: nil) |> Repo.update!()

    Application.put_env(
      :family_dashboard,
      :profile_bootstrap_password,
      "fresh-operator-only-password"
    )

    on_exit(fn -> Application.delete_env(:family_dashboard, :profile_bootstrap_password) end)
    assert :ok = Accounts.bootstrap()
    assert Accounts.authenticate(family.slug, adult.name, "test-password") == nil
    assert Accounts.authenticate(family.slug, adult.name, "fresh-operator-only-password")
  end

  test "native runtime uses the generated signing secret" do
    previous = System.get_env("SECRET_KEY_BASE")
    System.put_env("SECRET_KEY_BASE", String.duplicate("private-installation-secret", 4))

    on_exit(fn ->
      if previous,
        do: System.put_env("SECRET_KEY_BASE", previous),
        else: System.delete_env("SECRET_KEY_BASE")
    end)

    config = Config.Reader.read!("config/runtime.exs", env: :dev)

    assert config[:family_dashboard][FamilyWeb.Endpoint][:secret_key_base] ==
             System.get_env("SECRET_KEY_BASE")
  end
end
