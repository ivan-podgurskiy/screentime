defmodule FamilyWeb.ProfileAccessTest do
  use FamilyWeb.ConnCase
  import Phoenix.LiveViewTest
  import Family.Fixtures
  alias Family.{Repo, Member, Scope, Accounts, Ingestion}
  @password "test-personal-password"

  setup do
    family = household()

    members =
      for {name, role} <- [
            {"Alex", "parent"},
            {"Emma", "child"},
            {"Noah", "child"},
            {"Sam", "parent"}
          ],
          into: %{} do
        m =
          Repo.insert!(%Member{
            family_id: family.id,
            name: name,
            role: role,
            password_hash: Accounts.hash_password(@password)
          })

        {_, token} = device(m, "#{name} device")

        Ingestion.ingest(
          Ingestion.authenticate(token),
          batch(%{"bundle_id" => "private.#{name}", "title" => "#{name} app"})
        )

        {name, m}
      end

    %{members: members}
  end

  defp login(conn, m) do
    {:ok, token} = Accounts.start_session(m)

    init_test_session(conn, %{
      session_id: token,
      member_id: m.id,
      auth_version: m.auth_version,
      authenticated_at: System.system_time(:second),
      family_slug: "test"
    })
  end

  test "old shared-password session grants no profile access", %{conn: conn} do
    conn =
      init_test_session(conn, %{
        authenticated_at: System.system_time(:second),
        family_slug: "test"
      })

    assert conn |> get("/") |> redirected_to() == "/login"
  end

  test "child cannot reveal sibling or adult data via URL or forged events", %{
    conn: conn,
    members: ms
  } do
    {:ok, view, _} = live(login(conn, ms["Emma"]), "/?to=2026-11-26&member_id=#{ms["Noah"].id}")
    assert has_element?(view, "#metric-device", "1h 00m")
    assert has_element?(view, "#current-profile-name", "Emma")
    assert has_element?(view, "#activity td strong", "Emma app")
    refute has_element?(view, "#activity td strong", "Noah app")
    refute has_element?(view, "#activity td strong", "Alex app")
    assert has_element?(view, "#family .member-card[phx-value-id='#{ms["Emma"].id}']")
    refute has_element?(view, "#family .member-card[phx-value-id='#{ms["Noah"].id}']")

    render_change(view, "filter", %{
      "member_id" => to_string(ms["Alex"].id),
      "days" => "7",
      "to" => "2026-11-26"
    })

    assert has_element?(view, "#metric-device", "1h 00m")
    refute has_element?(view, "#filters option", "Noah")
    refute has_element?(view, "#filters option", "Sam app")
  end

  test "adult sees self and both children but no other adult", %{conn: conn, members: ms} do
    {:ok, view, _} = live(login(conn, ms["Alex"]), "/?to=2026-11-26")
    assert has_element?(view, "#metric-device", "3h 00m")
    assert has_element?(view, "#filters option", "Emma")
    assert has_element?(view, "#filters option", "Noah")
    refute has_element?(view, "#filters option", "Sam")
    refute has_element?(view, "#activity td strong", "Sam app")
  end

  test "profile page rejects hidden create and password-reset commands from child", %{
    conn: conn,
    members: ms
  } do
    {:ok, view, _} = live(login(conn, ms["Emma"]), "/profiles")
    refute has_element?(view, "#new-profile-form")
    refute has_element?(view, "#profile-card-#{ms["Noah"].id}")

    render_submit(view, "create-profile", %{
      "profile" => %{"name" => "Intruder", "role" => "parent", "password" => @password}
    })

    refute Repo.get_by(Member, name: "Intruder")

    render_submit(view, "set-password", %{
      "member_id" => to_string(ms["Noah"].id),
      "password" => "malicious-new-password"
    })

    assert Accounts.authenticate("test", "Noah", @password)
  end

  test "adult creates a child profile through the form", %{conn: conn, members: ms} do
    {:ok, view, _} = live(login(conn, ms["Alex"]), "/profiles")

    view
    |> form("#new-profile-form", %{
      "profile" => %{"name" => "Mia", "role" => "child", "password" => @password}
    })
    |> render_submit()

    child = Repo.get_by!(Member, name: "Mia")
    assert has_element?(view, "#profile-card-#{child.id}")
    assert Accounts.authenticate("test", "Mia", @password).role == "child"
  end

  test "forged role in signed session is ignored", %{conn: conn, members: ms} do
    conn = login(conn, ms["Emma"]) |> put_session(:role, "parent")
    {:ok, view, _} = live(conn, "/profiles")
    refute has_element?(view, "#new-profile-form")
  end

  test "reset revokes both new requests and already connected member views", %{
    conn: conn,
    members: ms
  } do
    conn = login(conn, ms["Emma"])
    {:ok, view, _} = live(conn, "/")

    assert {:ok, _} =
             Accounts.set_password(
               Scope.for_member(ms["Alex"]),
               ms["Emma"].id,
               "replacement-long-password"
             )

    assert_redirect(view, "/login")
    assert conn |> get("/") |> redirected_to() == "/login"
  end

  test "password forms use POST even before LiveView connects", %{conn: conn, members: ms} do
    {:ok, view, _} = live(login(conn, ms["Alex"]), "/profiles")
    assert has_element?(view, "#new-profile-form[method=post]")
    assert has_element?(view, "#password-form-#{ms["Emma"].id}[method=post]")
  end

  test "successful profile switch disconnects the prior browser session", %{
    conn: conn,
    members: ms
  } do
    conn = conn |> init_test_session(%{live_socket_id: "prior-browser-session"})
    FamilyWeb.Endpoint.subscribe("prior-browser-session")
    conn = post(conn, "/login", %{"name" => ms["Emma"].name, "password" => @password})
    assert redirected_to(conn) == "/"
    assert_receive %Phoenix.Socket.Broadcast{event: "disconnect"}
  end

  test "browser identity check exposes only the authenticated member ID", %{
    conn: conn,
    members: ms
  } do
    assert conn |> get("/session") |> json_response(401) == %{"error" => "Sign in required"}
    conn = login(recycle(conn), ms["Emma"])
    assert conn |> get("/session") |> json_response(200) == %{"member_id" => ms["Emma"].id}
  end
end
