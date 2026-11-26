defmodule FamilyWeb.Auth do
  import Plug.Conn
  import Phoenix.Controller

  def valid_session?(session) do
    now = System.system_time(:second)
    stamp = session["authenticated_at"] || session[:authenticated_at]
    slug = session["family_slug"] || session[:family_slug]

    is_integer(stamp) and stamp <= now and now - stamp < max_age() and
      slug == Application.fetch_env!(:family_dashboard, :family_slug)
  end

  defp max_age, do: Application.get_env(:family_dashboard, :session_max_age_seconds, 43_200)

  def init(options), do: options

  def call(conn, :require_login) do
    if valid_session?(get_session(conn)), do: conn, else: conn |> redirect(to: "/login") |> halt()
  end

  def on_mount(:default, _params, session, socket) do
    if valid_session?(session) do
      if Phoenix.LiveView.connected?(socket) do
        stamp = session["authenticated_at"] || session[:authenticated_at]
        remaining = max_age() - (System.system_time(:second) - stamp)
        Process.send_after(self(), :session_expired, max(remaining, 0) * 1000)
      end

      {:cont, socket}
    else
      {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
    end
  end
end
