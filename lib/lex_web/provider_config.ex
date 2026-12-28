defmodule LexWeb.ProviderConfig do
  def enabled?(provider), do: match?({:ok, _}, config(provider))

  def config(:telegram), do: credential("TELEGRAM_BOT_TOKEN")

  def config(:google) do
    with {:ok, id} <- credential("GOOGLE_CLIENT_ID"),
         {:ok, secret} <- credential("GOOGLE_CLIENT_SECRET") do
      {:ok,
       [
         client_id: id,
         client_secret: secret,
         redirect_uri: LexWeb.Endpoint.url() <> "/login/google/callback"
       ]}
    end
  end

  defp credential(name) do
    case System.get_env(name) do
      value when value in [nil, ""] -> :error
      value -> {:ok, value}
    end
  end
end
