defmodule Lex.ProviderConfig do
  def enabled?(:google), do: google_auth_enabled?()
  def enabled?(:telegram), do: telegram_auth_enabled?()

  def google_auth_enabled?, do: match?({:ok, _}, google_credentials())

  def google_credentials do
    with {:ok, id} <- credential("GOOGLE_CLIENT_ID"),
         {:ok, secret} <- credential("GOOGLE_CLIENT_SECRET") do
      {:ok, [client_id: id, client_secret: secret]}
    end
  end

  def telegram_auth_enabled?, do: match?({:ok, _}, telegram_bot_token())

  def telegram_bot_token, do: credential("TELEGRAM_BOT_TOKEN")

  defp credential(name) do
    value = System.get_env(name, "")
    if String.trim(value) == "", do: :error, else: {:ok, value}
  end
end
