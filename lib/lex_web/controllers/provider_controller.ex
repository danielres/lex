defmodule LexWeb.ProviderController do
  use LexWeb, :controller
  alias Assent.Strategy.Google
  alias Assent.Strategy.Telegram
  alias Lex.Accounts.Identities
  alias Lex.Accounts.User
  alias Lex.ProviderConfig
  require Logger

  def start(conn, %{"provider" => provider}) do
    # Another tab may have changed accounts since this form was rendered.
    if conn.body_params["link_user_id"] == actor_id(conn) do
      start_login(conn, provider)
    else
      conn
      |> put_flash(:error, "Your session changed. Please try again.")
      |> redirect(to: if(actor_id(conn), do: ~p"/account", else: ~p"/sign-in"))
    end
  end

  defp start_login(conn, "google") do
    with {:ok, config} <- google_config(),
         {:ok, %{url: url, session_params: state}} <- Google.authorize_url(config) do
      begin_login(conn, :google, state, url)
    else
      error -> failed(conn, :google, :start, error)
    end
  end

  defp start_login(conn, "telegram") do
    state = Base.url_encode64(:crypto.strong_rand_bytes(32))
    origin = LexWeb.Endpoint.url()

    return_to = origin <> "/sign-in?state=" <> state

    with {:ok, token} <- ProviderConfig.telegram_bot_token(),
         {:ok, %{url: url}} <-
           Telegram.authorize_url(bot_token: token, origin: origin, return_to: return_to) do
      begin_login(conn, :telegram, state, url)
    else
      error -> failed(conn, :telegram, :start, error)
    end
  end

  defp start_login(conn, _), do: failed(conn, :unknown, :start, :unsupported_provider)

  defp google_config do
    with {:ok, credentials} <- ProviderConfig.google_credentials() do
      {:ok,
       Keyword.put(credentials, :redirect_uri, LexWeb.Endpoint.url() <> "/login/google/callback")}
    end
  end

  defp begin_login(conn, provider, state, url) do
    conn |> put_session(:login, {provider, actor_id(conn), state}) |> redirect(external: url)
  end

  def google(conn, params), do: callback(conn, :google, params)
  def telegram(conn, _), do: callback(conn, :telegram, conn.body_params)

  defp callback(conn, provider, params) do
    id = actor_id(conn)
    pending = get_session(conn, :login)
    conn = delete_session(conn, :login)

    with {:ok, state} <- login_state(pending, provider, id),
         {:ok, user} <- authenticate(provider, state, params, conn.assigns.current_user) do
      if ProviderConfig.telegram_auth_enabled?(),
        do: Lex.Access.Telegram.Sync.refresh_user(user.id)

      destination = if id, do: ~p"/account", else: get_session(conn, :return_to) || ~p"/"

      conn
      |> delete_session(:return_to)
      |> configure_session(renew: true)
      |> AshAuthentication.Plug.Helpers.store_in_session(user)
      |> redirect(to: destination)
    else
      {:error, stage, reason} -> failed(conn, provider, stage, reason)
    end
  end

  defp login_state({provider, id, state}, provider, id), do: {:ok, state}
  defp login_state({provider, _, _}, provider, _), do: {:error, :session, :actor_mismatch}
  defp login_state({_, _, _}, _, _), do: {:error, :session, :provider_mismatch}
  defp login_state(_, _, _), do: {:error, :session, :missing_login}

  defp actor_id(conn), do: conn.assigns.current_user && conn.assigns.current_user.id

  defp failed(conn, provider, stage, reason) do
    flow = if actor_id(conn), do: :link, else: :sign_in

    Logger.warning(
      "Authentication failed provider=#{provider} flow=#{flow} stage=#{stage} reason=#{safe_reason(reason)}"
    )

    conn
    |> put_flash(:error, "Could not verify or link that identity.")
    |> redirect(to: if(actor_id(conn), do: ~p"/account", else: ~p"/sign-in"))
  end

  # Provider errors can contain credentials and personal information.
  defp safe_reason({:error, reason}), do: safe_reason(reason)
  defp safe_reason(%exception{}), do: inspect(exception)
  defp safe_reason(reason) when is_atom(reason), do: reason
  defp safe_reason(_), do: :unknown

  defp authenticate(:google, state, params, actor) do
    with {:ok, config} <- step(google_config(), :config),
         config = Keyword.put(config, :session_params, state),
         {:ok, %{user: claims}} <- step(Google.callback(config, params), :callback),
         {:ok, user} <- step(Identities.resolve(:google, claims, actor, nil), :identity),
         {:ok, token, _} <- step(AshAuthentication.Jwt.token_for_user(user), :token) do
      {:ok, Ash.Resource.put_metadata(user, :token, token)}
    end
  end

  defp authenticate(:telegram, state, %{"state" => state, "telegram" => params}, actor) do
    with {:ok, _token} <- step(ProviderConfig.telegram_bot_token(), :config) do
      strategy = AshAuthentication.Info.strategy!(User, :telegram)

      AshAuthentication.Strategy.action(strategy, :sign_in, params, actor: actor)
      |> step(:sign_in)
    end
  end

  defp authenticate(:telegram, _, _, _), do: {:error, :callback, :invalid_payload_or_state}

  defp step(:error, stage), do: {:error, stage, :error}
  defp step({:error, reason}, stage), do: {:error, stage, reason}
  defp step(result, _stage), do: result
end
