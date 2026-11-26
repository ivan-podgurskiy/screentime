defmodule FamilyWeb.Auth do
  import Plug.Conn
  import Phoenix.Controller
  import Ecto.Query
  alias Family.{Repo, Member, Household, Scope, LoginSession}

  def current_member(session) do
    now = System.system_time(:second)
    stamp = value(session, :authenticated_at)
    id = value(session, :member_id)
    version = value(session, :auth_version)
    slug = value(session, :family_slug)
    token = value(session, :session_id)
    current_time = DateTime.utc_now()

    if is_integer(stamp) and stamp <= now and now - stamp < max_age() and
         is_integer(id) and id > 0 and id <= 2_147_483_647 and is_integer(version) and
         is_binary(token) and byte_size(token) in 32..128 and
         slug == Application.fetch_env!(:family_dashboard, :family_slug) do
      Repo.one(
        from m in Member,
          join: f in Household,
          on: m.family_id == f.id,
          join: login in LoginSession,
          on: login.member_id == m.id,
          where:
            m.id == ^id and m.auth_version == ^version and f.slug == ^slug and
              not is_nil(m.password_hash) and login.token_hash == ^:crypto.hash(:sha256, token) and
              login.expires_at > ^current_time,
          preload: [:family]
      )
    end
  end

  def valid_session?(session), do: not is_nil(current_member(session))
  defp value(session, key), do: session[to_string(key)] || session[key]
  defp max_age, do: Application.get_env(:family_dashboard, :session_max_age_seconds, 43_200)
  def init(options), do: options

  def call(conn, :require_login) do
    if member = current_member(get_session(conn)),
      do: assign(conn, :current_scope, Scope.for_member(member)),
      else: conn |> redirect(to: "/login") |> halt()
  end

  def on_mount(:default, _params, session, socket) do
    if member = current_member(session) do
      if Phoenix.LiveView.connected?(socket) do
        Phoenix.PubSub.subscribe(Family.PubSub, "member:#{member.id}")
        remaining = max_age() - (System.system_time(:second) - value(session, :authenticated_at))
        Process.send_after(self(), :session_expired, max(remaining, 0) * 1000)
      end

      socket =
        socket
        |> Phoenix.Component.assign(:current_scope, Scope.for_member(member))
        |> Phoenix.LiveView.attach_hook(:profile_params, :handle_params, fn _, _, socket ->
          revalidate(socket, session)
        end)
        |> Phoenix.LiveView.attach_hook(:profile_events, :handle_event, fn _, _, socket ->
          revalidate(socket, session)
        end)
        |> Phoenix.LiveView.attach_hook(:profile_info, :handle_info, fn
          :session_expired, socket -> {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
          _, socket -> revalidate(socket, session)
        end)

      {:cont, socket}
    else
      {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
    end
  end

  defp revalidate(socket, session) do
    if member = current_member(session),
      do: {:cont, Phoenix.Component.assign(socket, :current_scope, Scope.for_member(member))},
      else: {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
  end
end
