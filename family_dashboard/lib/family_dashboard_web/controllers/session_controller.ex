defmodule FamilyWeb.SessionController do
  use FamilyWeb, :controller

  def new(conn, _),
    do: render(conn, :login, error: nil, form: Phoenix.Component.to_form(%{"name" => ""}))

  def create(conn, %{"name" => name, "password" => password}) do
    slug = Application.fetch_env!(:family_dashboard, :family_slug)

    with %Family.Member{} = member <- Family.Accounts.authenticate(slug, name, password),
         {:ok, token} <- Family.Accounts.start_session(member, get_session(conn, :session_id)) do
      if old = get_session(conn, :live_socket_id),
        do: FamilyWeb.Endpoint.broadcast(old, "disconnect", %{})

      conn
      |> clear_session()
      |> configure_session(renew: true)
      |> put_session(:live_socket_id, "profile_session:" <> token)
      |> put_session(:session_id, token)
      |> put_session(:authenticated_at, System.system_time(:second))
      |> put_session(:family_slug, slug)
      |> put_session(:member_id, member.id)
      |> put_session(:auth_version, member.auth_version)
      |> redirect(to: "/")
    else
      _ -> failed_login(conn, if(is_binary(name), do: name, else: ""))
    end
  end

  def create(conn, _), do: failed_login(conn, "")

  defp failed_login(conn, name) do
    conn
    |> put_status(401)
    |> render(:login,
      error: "Name or password did not match.",
      form: Phoenix.Component.to_form(%{"name" => name})
    )
  end

  def status(conn, _) do
    conn = put_resp_header(conn, "cache-control", "no-store")

    if member = FamilyWeb.Auth.current_member(get_session(conn)),
      do: json(conn, %{member_id: member.id}),
      else: conn |> put_status(401) |> json(%{error: "Sign in required"})
  end

  def delete(conn, _) do
    Family.Accounts.end_session(get_session(conn, :session_id))

    if id = get_session(conn, :live_socket_id),
      do: FamilyWeb.Endpoint.broadcast(id, "disconnect", %{})

    conn |> clear_session() |> configure_session(drop: true) |> redirect(to: "/login")
  end
end
