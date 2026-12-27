defmodule AshAuthenticationTelegram.Strategy do
  @moduledoc """
  Telegram Login Widget strategy. The resolver must atomically consume the
  verified authentication timestamp and return the user for the verified subject.
  """
  defstruct [:resource, :bot_token, :resolver, :__spark_metadata__, name: :telegram]

  @entity %Spark.Dsl.Entity{
    name: :telegram,
    target: __MODULE__,
    auto_set_fields: [name: :telegram],
    schema: [
      bot_token: [type: :string, required: true, doc: "Environment variable holding the token"],
      resolver: [type: :atom, required: true]
    ]
  }
  use AshAuthentication.Strategy.Custom, entity: @entity

  def verify_login(params, token, now \\ System.system_time(:second)) do
    with %{"id" => id, "hash" => hash, "auth_date" => date} when is_binary(token) and token != "" <-
           params,
         false <- Map.has_key?(params, "user"),
         true <- Enum.all?(params, fn {_, value} -> is_binary(value) end),
         true <- Regex.match?(~r/\A[0-9a-f]{64}\z/, hash),
         {number, ""} when number > 0 <- Integer.parse(id),
         {time, ""} when (now - time) in 0..300 <- Integer.parse(date),
         {:ok, %{user: user}} <-
           Assent.Strategy.Telegram.callback(
             [bot_token: token, authorization_channel: :login_widget],
             params
           ) do
      {:ok, user, time}
    else
      _ -> {:error, :invalid_telegram_login}
    end
  end
end
