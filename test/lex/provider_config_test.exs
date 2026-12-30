defmodule Lex.ProviderConfigTest do
  use ExUnit.Case

  import Lex.TestEnv
  alias Lex.ProviderConfig

  test "Google and Telegram can be enabled independently" do
    set_test_env("GOOGLE_CLIENT_ID", "client")
    set_test_env("GOOGLE_CLIENT_SECRET", "secret")
    set_test_env("TELEGRAM_BOT_TOKEN", "  ")

    assert {:ok, [client_id: "client", client_secret: "secret"]} =
             ProviderConfig.google_credentials()

    assert ProviderConfig.google_auth_enabled?()
    refute ProviderConfig.telegram_auth_enabled?()

    set_test_env("TELEGRAM_BOT_TOKEN", "123456:example")
    set_test_env("GOOGLE_CLIENT_SECRET", "")
    assert {:ok, "123456:example"} = ProviderConfig.telegram_bot_token()
    assert ProviderConfig.telegram_auth_enabled?()
    refute ProviderConfig.google_auth_enabled?()
  end
end
