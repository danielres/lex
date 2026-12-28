defmodule Lex.Access.Telegram.Bot do
  alias Lex.Access.Reconciliation
  alias Lex.Access.Source
  alias Lex.Access.SourceGrants
  alias Lex.Access.Telegram.Provider
  alias Lex.Access.Telegram.Sync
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
          "chat" => %{"type" => type, "id" => _} = chat,
          "new_chat_member" => %{"status" => status}
        }
      })
      when type in ["group", "supergroup"] and is_integer(id) do
    subject = to_string(chat["id"])
    available = status == "administrator"

    with :ok <- update_group(id, subject, chat, available) do
      # TODO: Reduce repeated group discovery. See scaling.md.
      #
      # Each open AdminLive with a linked Telegram account rechecks every
      # candidate group with Telegram, even when only one group changed.
      #
      # Investigate looking up the creator when the bot becomes an admin and
      # notifying only that user's sessions. Account for ownership transfers
      # and keep verifying ownership when connecting a group.
      Phoenix.PubSub.broadcast(Lex.PubSub, @topic, {__MODULE__, :groups_changed})
    end
  end

  def receive_update(%{
        "update_id" => id,
        "chat_member" => %{
          "chat" => %{"id" => chat},
          "new_chat_member" => %{"user" => %{"id" => user_id}} = member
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
           |> Ash.Query.filter(provider == :telegram and subject == ^to_string(user_id))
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
            SourceGrants.invalidate(source.id)
          end

          Ash.update!(source, attrs, authorize?: false)
          SourceGrants.affected_memberships(source.id)
      end
    end)
  end
end
