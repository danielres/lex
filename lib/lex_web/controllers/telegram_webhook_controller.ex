defmodule LexWeb.TelegramWebhookController do
  use LexWeb, :controller

  def create(conn, _) do
    with true <- Lex.ProviderConfig.telegram_auth_enabled?(),
         {:ok, secret} when byte_size(secret) > 0 <- System.fetch_env("TELEGRAM_WEBHOOK_SECRET"),
         [given] <- get_req_header(conn, "x-telegram-bot-api-secret-token"),
         true <- Plug.Crypto.secure_compare(secret, given) do
      :ok = Lex.Access.Telegram.Bot.receive_update(conn.body_params)
      json(conn, %{ok: true})
    else
      _ -> send_resp(conn, 403, "")
    end
  end
end
