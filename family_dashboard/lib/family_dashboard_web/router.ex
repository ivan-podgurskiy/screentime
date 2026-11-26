defmodule FamilyWeb.Router do
  use FamilyWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {FamilyWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :authenticated do
    plug FamilyWeb.Auth, :require_login
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", FamilyWeb do
    pipe_through :browser
    get "/login", SessionController, :new
    get "/session", SessionController, :status
    post "/login", SessionController, :create
    delete "/logout", SessionController, :delete
  end

  scope "/", FamilyWeb do
    pipe_through [:browser, :authenticated]

    live_session :household, on_mount: [{FamilyWeb.Auth, :default}] do
      live "/", DashboardLive
      live "/profiles", ProfilesLive
    end
  end

  scope "/api/v1", FamilyWeb do
    pipe_through :api
    post "/sessions", IngestionController, :create
  end
end
