defmodule FamilyWeb.DashboardTest do
  use FamilyWeb.ConnCase
  import Phoenix.LiveViewTest
  import Family.Fixtures

  setup do
    family = household()
    child = member(family, "Emma")

    Family.Repo.insert!(%Family.Member{
      family_id: family.id,
      name: "Alex",
      role: "parent",
      password_hash: Family.Accounts.hash_password("test-password")
    })

    {device, token} = device(child, "Emma's Mac")
    Family.Ingestion.ingest(Family.Ingestion.authenticate(token), batch())
    %{family: family, child: child, device: device}
  end

  defp signed_in(conn) do
    actor = Family.Repo.get_by!(Family.Member, name: "Alex")

    {:ok, token} = Family.Accounts.start_session(actor)

    conn
    |> init_test_session(%{
      authenticated_at: System.system_time(:second),
      family_slug: "test",
      session_id: token,
      member_id: actor.id,
      auth_version: actor.auth_version
    })
  end

  test "dashboard requires login", %{conn: conn} do
    assert conn |> get("/") |> redirected_to() == "/login"
  end

  test "wrong password cannot create an authenticated session", %{conn: conn} do
    conn = post(conn, "/login", %{"name" => "Alex", "password" => "wrong"})
    assert html_response(conn, 401) =~ "Name or password did not match"
    refute get_session(conn, :authenticated_at)
  end

  test "valid password signs in and logout removes access", %{conn: conn} do
    conn = post(conn, "/login", %{"name" => "Alex", "password" => "test-password"})
    assert redirected_to(conn) == "/"
    assert get_session(conn, :family_slug) == "test"
    conn = conn |> recycle() |> delete("/logout")
    assert redirected_to(conn) == "/login"
    refute get_session(conn, :authenticated_at)
  end

  test "expired sessions cannot mount LiveView", %{conn: conn} do
    conn =
      signed_in(conn) |> put_session(:authenticated_at, System.system_time(:second) - 50_000)

    assert conn |> get("/") |> redirected_to() == "/login"
  end

  test "filters update actual analytics and preserve household scope", %{conn: conn, child: child} do
    {:ok, view, html} = live(signed_in(conn), "/?to=2026-11-26&days=7")
    assert html =~ "Family overview"
    assert html =~ "Safari"
    assert has_element?(view, "#metric-device", "1h 00m")

    view
    |> form("#filters", %{
      "member_id" => to_string(child.id),
      "device_id" => "",
      "application_id" => "",
      "days" => "7",
      "to" => "2026-11-26"
    })
    |> render_change()

    assert has_element?(view, "#metric-device", "1h 00m")
    other_child = household("other") |> member("Hidden child")

    render_change(view, "filter", %{
      "member_id" => to_string(other_child.id),
      "device_id" => "",
      "application_id" => "",
      "days" => "7",
      "to" => "2026-11-26"
    })

    assert has_element?(view, "#metric-device", "0m")
    refute render(view) =~ "Hidden child"
  end

  test "invalid URL dates and filters do not crash", %{conn: conn} do
    {:ok, view, _} = live(signed_in(conn), "/?to=not-a-date&days=100000&member_id=bad")
    assert has_element?(view, "#filters")
  end

  test "a connected view redirects when its login expires", %{conn: conn} do
    Application.put_env(:family_dashboard, :session_max_age_seconds, 2)
    on_exit(fn -> Application.delete_env(:family_dashboard, :session_max_age_seconds) end)
    conn = signed_in(conn)
    {:ok, view, _} = live(conn, "/?to=2026-11-26&days=7")
    assert_redirect(view, "/login", 3500)
  end

  test "logout is a native CSRF-protected form", %{conn: conn} do
    {:ok, view, _} = live(signed_in(conn), "/")
    assert has_element?(view, "form[action='/logout'] input[name='_method'][value='delete']")
    assert has_element?(view, "form[action='/logout'] input[name='_csrf_token']")
  end

  test "committed ingestion refreshes connected dashboard", %{conn: conn} do
    {:ok, view, _} = live(signed_in(conn), "/?to=2026-11-26&days=7")
    send(view.pid, :usage_updated)
    assert render(view) =~ "Family overview"
  end
end
