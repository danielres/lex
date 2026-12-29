defmodule Lex.Access.Telegram.BotTest do
  use Lex.DataCase

  alias Lex.Access.Source
  alias Lex.Access.Telegram.Bot

  test "the bot's role follows the latest Telegram update" do
    change_role(1, "member")
    assert_role(:member, false)

    change_role(2, "administrator")
    assert_role(:administrator, true)

    change_role(3, "left")
    change_role(3, "administrator")
    change_role(2, "administrator")
    assert_role(:unavailable, false)
  end

  defp change_role(id, status) do
    assert :ok =
             Bot.receive_update(%{
               "update_id" => id,
               "my_chat_member" => %{
                 "chat" => %{"id" => -11, "title" => "Hikers", "type" => "group"},
                 "new_chat_member" => %{"status" => status}
               }
             })
  end

  defp assert_role(role, available?) do
    source =
      Ash.get!(Source, [provider: :telegram, subject: "-11"],
        load: [:available],
        authorize?: false
      )

    assert source.bot_role == role
    assert source.available == available?
    assert Source.available?(source) == available?
  end
end
