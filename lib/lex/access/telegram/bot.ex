defmodule Lex.Access.Telegram.Bot do
  alias Lex.Access.{Source, Reconciliation}
  alias Lex.Access.Telegram.{Provider, Sync}
  alias Lex.Accounts.ExternalIdentity
  require Ash.Query

  @topic "telegram:groups"

  def subscribe_groups do
    Phoenix.PubSub.subscribe(Lex.PubSub, @topic)
  end

  def username do
    case System.get_env("TELEGRAM_BOT_USERNAME", "")
         |> String.trim()
         |> String.trim_leading("@") do
      "" -> nil
      name -> "@" <> name
    end
  end

  def receive_update(%{
        "update_id" => id,
        "my_chat_member" => %{
          "chat" => %{"type" => type, "id" => chat_id} = chat,
          "new_chat_member" => %{"status" => status}
        }
      })
      when type in ["group", "supergroup"] and is_integer(id) do
    subject = to_string(chat_id)
    available = status == "administrator"

    with :ok <- update_group(id, subject, chat, available) do
      Phoenix.PubSub.broadcast(Lex.PubSub, @topic, {__MODULE__, :groups_changed})
    end
  end

  def receive_update(%{
        "update_id" => id,
        "chat_member" => %{
          "chat" => %{"id" => chat},
          "new_chat_member" => %{"user" => %{"id" => uid}} = member
        }
      })
      when is_integer(id) do
    with %Source{} = source <-
           Source
           |> Ash.Query.filter(
             provider == :telegram and subject == ^to_string(chat) and not is_nil(claimed_at) and
               is_nil(disabled_at)
           )
           |> Ash.read_one!(authorize?: false),
         %ExternalIdentity{} = identity <-
           ExternalIdentity
           |> Ash.Query.filter(provider == :telegram and subject == ^to_string(uid))
           |> Ash.read_one!(authorize?: false) do
      Sync.observe(source, identity, id, Provider.classify(member))
    else
      nil -> :ok
    end
  end

  def receive_update(_), do: :ok

  defp update_group(id, subject, chat, available) do
    Reconciliation.apply_changes(fn ->
      source =
        Source
        |> Ash.Query.filter(provider == :telegram and subject == ^subject)
        |> Ash.Query.lock("FOR UPDATE")
        |> Ash.read_one!(authorize?: false)

      attrs = %{title: chat["title"] || subject, available: available, last_update_id: id}

      cond do
        is_nil(source) ->
          Ash.create!(Source, Map.merge(attrs, %{provider: :telegram, subject: subject}),
            authorize?: false
          )

          []

        source.last_update_id && source.last_update_id >= id ->
          []

        true ->
          if source.available and not available do
            Lex.Access.Grant
            |> Ash.Query.filter(source_id == ^source.id and is_nil(revoked_at))
            |> Ash.read!(authorize?: false)
            |> Enum.each(
              &Ash.update!(&1, %{last_verified_at: nil}, action: :verify, authorize?: false)
            )
          end

          Ash.update!(source, attrs, authorize?: false)
          Sync.pairs(source.id)
      end
    end)
  end
end
