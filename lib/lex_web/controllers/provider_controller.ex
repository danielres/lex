defmodule LexWeb.ProviderController do
  use LexWeb, :controller
  alias Assent.Strategy.{Google, Telegram}
  alias Lex.Accounts.{Identities, User}

  def start(conn, %{"provider" => "google"}) do
    with {:ok, config} <- google_config(),
         {:ok, %{url: url, session_params: state}} <- Google.authorize_url(config) do
      begin_login(conn, :google, state, url)
    else
      _ -> failed(conn)
    end
  end

  def start(conn, %{"provider" => "telegram"}) do
    state = Base.url_encode64(:crypto.strong_rand_bytes(32))
    origin = LexWeb.Endpoint.url()

    with {:ok, token} <- System.fetch_env("TELEGRAM_BOT_TOKEN"),
         {:ok, %{url: url}} <-
           Telegram.authorize_url(
             bot_token: token,
             origin: origin,
             return_to: origin <> "/sign-in?state=" <> state
           ) do
      begin_login(conn, :telegram, state, url)
    else
      _ -> failed(conn)
    end
  end

  def start(conn, _), do: failed(conn)

  defp begin_login(conn, provider, state, url) do
    conn |> put_session(:login, {provider, actor_id(conn), state}) |> redirect(external: url)
  end

  def google(conn, params), do: callback(conn, Map.put(params, "provider", "google"))
  def telegram(conn, _), do: callback(conn, Map.put(conn.body_params, "provider", "telegram"))

  defp callback(conn, params) do
    id = actor_id(conn)
    pending = get_session(conn, :login)
    conn = delete_session(conn, :login)

    with {provider, ^id, state} <- pending,
         {:ok, user} <- authenticate(provider, state, params, conn.assigns.current_user) do
      :ok = Lex.Access.WhitelistedEmails.match_verified(user)
      :ok = Lex.Access.Telegram.Sync.refresh_user(user.id)

      destination = if id, do: ~p"/account", else: get_session(conn, :return_to) || ~p"/"

      conn
      |> delete_session(:return_to)
      |> configure_session(renew: true)
      |> AshAuthentication.Plug.Helpers.store_in_session(user)
      |> redirect(to: destination)
    else
      _ -> failed(conn)
    end
  end

  defp actor_id(conn), do: conn.assigns.current_user && conn.assigns.current_user.id

  defp failed(conn),
    do:
      conn
      |> put_flash(:error, "Could not verify or link that identity.")
      |> redirect(to: if(actor_id(conn), do: ~p"/account", else: ~p"/sign-in"))

  defp authenticate(:google, state, %{"provider" => "google"} = params, actor) do
    with {:ok, config} <- google_config(),
         {:ok, %{user: claims}} <-
           Google.callback(
             Keyword.put(config, :session_params, state),
             Map.delete(params, "provider")
           ),
         {:ok, user} <- Identities.resolve(:google, claims, actor, nil),
         {:ok, token, _} <- AshAuthentication.Jwt.token_for_user(user) do
      {:ok, Ash.Resource.put_metadata(user, :token, token)}
    end
  end

  defp authenticate(
         :telegram,
         state,
         %{"provider" => "telegram", "state" => state, "telegram" => params},
         actor
       ) do
    strategy = AshAuthentication.Info.strategy!(User, :telegram)
    AshAuthentication.Strategy.action(strategy, :sign_in, params, actor: actor)
  end

  defp authenticate(_, _, _, _), do: :error

  defp google_config do
    with {:ok, id} <- System.fetch_env("GOOGLE_CLIENT_ID"),
         {:ok, secret} <- System.fetch_env("GOOGLE_CLIENT_SECRET") do
      {:ok,
       [
         client_id: id,
         client_secret: secret,
         redirect_uri: LexWeb.Endpoint.url() <> "/login/google/callback"
       ]}
    end
  end
end
