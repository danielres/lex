defimpl AshAuthentication.Strategy, for: AshAuthenticationTelegram.Strategy do
  alias AshAuthenticationTelegram.Strategy
  def name(strategy), do: strategy.name
  def phases(_), do: [:callback]
  def actions(_), do: [:sign_in]
  def routes(_), do: [{"/user/telegram/callback", :callback}]
  def method_for_phase(_, :callback), do: :post
  def tokens_required?(_), do: true

  def plug(strategy, :callback, conn) do
    result =
      action(strategy, :sign_in, conn.body_params["telegram"] || %{},
        actor: conn.assigns[:current_user]
      )

    AshAuthentication.Plug.Helpers.store_authentication_result(conn, result)
  end

  def action(strategy, :sign_in, params, opts) do
    with {:ok, claims, proof} <-
           Strategy.verify_login(params, System.get_env(strategy.bot_token)),
         {:ok, user} <- strategy.resolver.resolve(:telegram, claims, opts[:actor], proof),
         {:ok, token, _} <- AshAuthentication.Jwt.token_for_user(user) do
      {:ok, Ash.Resource.put_metadata(user, :token, token)}
    else
      _ -> {:error, AshAuthentication.Errors.AuthenticationFailed.exception(strategy: strategy)}
    end
  end
end
