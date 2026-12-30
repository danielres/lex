defmodule Lex.Access.Telegram.Provider do
  @moduledoc "Telegram membership observations. Unavailable data never establishes a departure."

  alias Lex.ProviderConfig
  alias Lex.RateLimiter

  @request_interval_ms 100

  def check(group, subject) do
    with {:ok, token} <- ProviderConfig.telegram_bot_token(),
         :ok <- RateLimiter.wait(:telegram, @request_interval_ms),
         {:ok, %Req.Response{status: 200, body: %{"ok" => true, "result" => result}}} <-
           Req.get("https://api.telegram.org/bot#{token}/getChatMember",
             params: [chat_id: group, user_id: subject],
             retry: false,
             redirect: false,
             receive_timeout: 5_000
           ) do
      classify(result)
    else
      # TODO: Investigate sharing Telegram's retry_after across callers if
      # throttling persists. See scaling.md.
      {:ok, %Req.Response{status: 429, body: %{"parameters" => %{"retry_after" => delay}}}}
      when is_integer(delay) and delay > 0 ->
        {:retry, delay}

      _ ->
        :unknown
    end
  end

  def classify(%{"status" => "creator"}), do: :creator
  def classify(%{"status" => status}) when status in ["administrator", "member"], do: :member
  def classify(%{"status" => "restricted", "is_member" => true}), do: :member
  def classify(%{"status" => "restricted", "is_member" => false}), do: :absent
  def classify(%{"status" => status}) when status in ["left", "kicked"], do: :absent
  def classify(_), do: :unknown
end
