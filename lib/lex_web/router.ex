defmodule LexWeb.Router do
  use LexWeb, :router
  use AshAuthentication.Phoenix.Router

  alias LexWeb.Router

  import AshAuthentication.Plug.Helpers

  post "/webhooks/telegram", LexWeb.TelegramWebhookController, :create

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {LexWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :load_from_session
    plug :remember_destination
  end

  defp remember_destination(
         %{method: "GET", assigns: %{current_user: nil}, request_path: "/" <> path} = conn,
         _
       ) do
    case String.split(path, "/", parts: 2) do
      ["account"] ->
        put_session(conn, :return_to, "/account")

      [space, _] when space not in ["", "login", "dev", "assets", "auth", "webhooks"] ->
        if Regex.match?(~r/^[a-z0-9-]+$/, space) and not String.contains?(path, "\\") and
             byte_size(path) < 1024 do
          put_session(conn, :return_to, "/" <> path)
        else
          conn
        end

      _ ->
        conn
    end
  end

  defp remember_destination(conn, _), do: conn

  pipeline :api do
    plug :accepts, ["json"]
    plug :load_from_bearer
    plug :set_actor, :user
  end

  scope "/", LexWeb do
    pipe_through :browser

    if Application.compile_env(:ash_authentication_dev_users, :enabled, false) do
      live "/dev/auth/sign-in", DevAuthLive
      post "/dev/auth/sign-in", DevAuthController, :login
    end

    ash_authentication_live_session :login do
      live "/sign-in", SignInLive
    end

    post "/login/:provider", ProviderController, :start
    get "/login/google/callback", ProviderController, :google
    post "/login/telegram/callback", ProviderController, :telegram

    post "/rpc/run", AshTypescriptRpcController, :run
    post "/rpc/validate", AshTypescriptRpcController, :validate
    get "/ash-typescript", PageController, :index

    sign_out_route AuthController, "/sign-out",
      overrides: [LexWeb.AuthOverrides, AshAuthentication.Phoenix.Overrides.Default]

    ash_authentication_live_session :app,
      on_mount: [
        {Router.LiveUserAuth, :live_user_required},
        {Router.LiveSpaceAccess, :default}
      ] do
      live "/", HomeLive
      live "/account", AccountLive

      scope "/:space_slug" do
        live "/join", OnboardingLive, :join
        live "/", SpaceLive
        live "/help", HelpLive
        live "/admin", AdminLive
        live "/admin/privileges", AdminLive.PrivilegesLive
        live "/members", MembersLive
        live "/topics", TopicsLive
        live "/wiki", WikiLive
        live "/items/types", ItemTypesLive, :index
        live "/items/types/:type_id", ItemTypeLive, :show
        live "/items", ItemsLive, :index
        live "/items/:id", ItemsLive, :show

        live "/wiki/:slug", PageLive, :show, metadata: %{variant: LexWeb.PageLive.Wiki}

        live "/wiki/:slug/versions", PageLive, :revisions,
          metadata: %{variant: LexWeb.PageLive.Wiki}

        live "/wiki/:slug/versions/:revision_number", PageLive, :revisions,
          metadata: %{variant: LexWeb.PageLive.Wiki}

        live "/topics/:slug", PageLive, :show, metadata: %{variant: LexWeb.PageLive.Topic}

        live "/topics/:slug/versions", PageLive, :revisions,
          metadata: %{variant: LexWeb.PageLive.Topic}

        live "/topics/:slug/versions/:revision_number", PageLive, :revisions,
          metadata: %{variant: LexWeb.PageLive.Topic}

        live "/members/:slug", PageLive, :show, metadata: %{variant: LexWeb.PageLive.Member}

        live "/members/:slug/versions", PageLive, :revisions,
          metadata: %{variant: LexWeb.PageLive.Member}

        live "/members/:slug/versions/:revision_number", PageLive, :revisions,
          metadata: %{variant: LexWeb.PageLive.Member}

        live "/members/former/:number", FormerMemberLive
      end
    end
  end

  # Other scopes may use custom stacks.
  # scope "/api", LexWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:lex, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: LexWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  if Application.compile_env(:lex, :dev_routes) do
    import AshAdmin.Router

    scope "/admin" do
      pipe_through :browser

      ash_admin "/"
    end
  end
end
