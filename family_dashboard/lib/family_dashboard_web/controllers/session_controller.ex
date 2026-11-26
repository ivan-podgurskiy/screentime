defmodule FamilyWeb.SessionController do
  use FamilyWeb, :controller

  def new(conn, _), do: render(conn, :login, error: nil)

  def create(conn, %{"password" => password}) when is_binary(password) do
    expected = Application.get_env(:family_dashboard, :dashboard_password)

    if is_binary(expected) and byte_size(expected) >= 12 and
         Plug.Crypto.secure_compare(
           :crypto.hash(:sha256, password),
           :crypto.hash(:sha256, expected)
         ) do
      conn
      |> configure_session(renew: true)
      |> put_session(
        :live_socket_id,
        "household_session:" <> Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
      )
      |> put_session(:authenticated_at, System.system_time(:second))
      |> put_session(:family_slug, Application.fetch_env!(:family_dashboard, :family_slug))
      |> redirect(to: "/")
    else
      conn
      |> put_status(401)
      |> render(:login,
        error: "Password did not match. Check DASHBOARD_PASSWORD in your local .env."
      )
    end
  end

  def create(conn, _),
    do: conn |> put_status(401) |> render(:login, error: "Password did not match.")

  def delete(conn, _) do
    if id = get_session(conn, :live_socket_id),
      do: FamilyWeb.Endpoint.broadcast(id, "disconnect", %{})

    conn |> clear_session() |> configure_session(drop: true) |> redirect(to: "/login")
  end
end
