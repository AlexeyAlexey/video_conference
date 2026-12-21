defmodule VideoConferenceWeb.SignalingServerAdminPortal.Router do
  use VideoConferenceWeb, :router

  import VideoConferenceWeb.SignalingServerAdminPortal.AdminAuth

  alias VideoConferenceWeb.SignalingServerAdminPortal.ApiKeyAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {VideoConferenceWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_admin
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api/application", VideoConferenceWeb.SignalingServerAdminPortal.Applications do
    pipe_through [:api, ApiKeyAuth]

    post "/shared-link-connection-credentials",
         SharedLinkConnectionCredentialsController,
         :show
  end

  scope "/api/public", VideoConferenceWeb.SignalingServerAdminPortal.Public do
    pipe_through [:api]

    get "/signaling-server/public-key", PublicKeyController, :show
  end

  scope "/", VideoConferenceWeb.SignalingServerAdminPortal do
    pipe_through [:browser, :redirect_if_admin_is_authenticated]

    get "/log-in", SessionController, :new
    post "/log-in", SessionController, :create
  end

  scope "/", VideoConferenceWeb.SignalingServerAdminPortal do
    pipe_through [:browser, :require_authenticated_admin]

    delete "/log-out", SessionController, :delete
    post "/update-password", SessionController, :update_password

    live_session :signaling_server_admin,
      on_mount: [
        {VideoConferenceWeb.SignalingServerAdminPortal.AdminAuth, :mount_current_scope},
        {VideoConferenceWeb.SignalingServerAdminPortal.AdminAuth, :ensure_authenticated},
        {VideoConferenceWeb.SignalingServerAdminPortal.AdminAuth, :admin_sidebar}
      ] do
      live "/", DashboardLive, :index
      live "/settings", SettingsLive, :edit
      live "/applications", ApplicationsLive, :index
      live "/applications/new", ApplicationsLive, :new
      live "/applications/api-keys", ApiKeysLive, :index
      live "/signaling-servers", SignalingServersLive, :index
      live "/signaling-servers/new", SignalingServersLive, :new
      live "/signaling-servers/:id/assign", SignalingServersLive, :assign
      live "/signaling-servers/api-keys", SignalingServerApiKeysLive, :index
      live "/signing-keys", SigningKeysLive, :index

      # Mirror routes for LiveView URL resolution only, see the note below.
      live "/signaling-server-admin", DashboardLive, :index
      live "/signaling-server-admin/settings", SettingsLive, :edit
      live "/signaling-server-admin/applications", ApplicationsLive, :index
      live "/signaling-server-admin/applications/new", ApplicationsLive, :new

      live "/signaling-server-admin/applications/api-keys",
           ApiKeysLive,
           :index

      live "/signaling-server-admin/signaling-servers", SignalingServersLive, :index
      live "/signaling-server-admin/signaling-servers/new", SignalingServersLive, :new

      live "/signaling-server-admin/signaling-servers/:id/assign",
           SignalingServersLive,
           :assign

      live "/signaling-server-admin/signaling-servers/api-keys",
           SignalingServerApiKeysLive,
           :index

      live "/signaling-server-admin/signing-keys", SigningKeysLive, :index
    end
  end

  # The main router forwards "/signaling-server-admin" to this router, so at
  # dispatch time this router sees the stripped path ("/", "/settings").
  # LiveView channel mounts, however, verify that the public connect URL
  # ("/signaling-server-admin/...") resolves to the same LiveView and
  # live_session in this router. The "/signaling-server-admin"-prefixed mirror
  # routes above exist only so that `Phoenix.Router.route_info/4` resolves
  # those public paths; they are never hit at dispatch time because requests
  # always arrive stripped.
end
