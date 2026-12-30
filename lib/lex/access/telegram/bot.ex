defmodule Lex.Access.Telegram.Bot do
  alias Lex.Access.Changes
  alias Lex.Access.Source
  alias Lex.Access.SourceGrants
  alias Lex.Access.Telegram.Provider
  alias Lex.Access.Telegram.Sync
  alias Lex.Accounts.ExternalIdentity
  alias Lex.Repo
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
        "my_chat_member" =>
          %{
            "date" => date,
            "chat" => %{"type" => type, "id" => _},
            "new_chat_member" => %{"status" => _}
          } = change
      })
      when type in ["group", "supergroup"] and is_integer(id) and is_integer(date) do
    chat = change["chat"]
    role = bot_role(change["new_chat_member"]["status"])

    with {:ok, result} <- Repo.transaction(fn -> update_group({date, id}, chat, role) end) do
      after_group_update(result)
    end
  end

  def receive_update(%{
        "update_id" => id,
        "chat_member" =>
          %{
            "date" => date,
            "chat" => %{"id" => _},
            "new_chat_member" => %{"user" => %{"id" => _}}
          } = change
      })
      when is_integer(id) and is_integer(date) do
    chat_id = change["chat"]["id"]
    member = change["new_chat_member"]
    user_id = member["user"]["id"]

    with %Source{} = source <-
           Source
           |> Ash.Query.filter(
             provider == :telegram and subject == ^to_string(chat_id) and available and
               not is_nil(claimed_at)
           )
           |> Ash.read_one!(authorize?: false),
         true <- Sync.newer_update?(source, {date, id}),
         %ExternalIdentity{} = identity <-
           ExternalIdentity
           |> Ash.Query.filter(provider == :telegram and subject == ^to_string(user_id))
           |> Ash.read_one!(authorize?: false) do
      Sync.observe(source, identity, {date, id}, Provider.classify(member))
    else
      false -> :ok
      nil -> :ok
    end
  end

  def receive_update(_), do: :ok

  defp bot_role("administrator"), do: :administrator
  defp bot_role("member"), do: :member
  defp bot_role(_status), do: :unavailable

  defp update_group({date, id}, chat, role) do
    subject = to_string(chat["id"])

    source =
      Source
      |> Ash.Query.filter(provider == :telegram and subject == ^subject)
      |> Ash.Query.lock("FOR UPDATE")
      |> Ash.read_one!(authorize?: false)

    attrs = %{
      title: chat["title"] || subject,
      bot_role: role,
      last_update_date: date,
      last_update_id: id
    }

    cond do
      is_nil(source) ->
        Ash.create!(Source, Map.merge(attrs, %{provider: :telegram, subject: subject}),
          authorize?: false
        )

        :added

      not Sync.newer_update?(source, {date, id}) ->
        :ignored

      true ->
        updated = Ash.update!(source, attrs, authorize?: false)
        role_change(source, updated)
    end
  end

  defp role_change(previous, current) do
    case {Source.available?(previous), Source.available?(current)} do
      {true, false} ->
        {:removed, SourceGrants.invalidate(current.id)}

      {false, true} ->
        {:returned, current}

      _ ->
        :updated
    end
  end

  defp after_group_update(:ignored), do: :ok

  defp after_group_update(result) do
    case result do
      {:removed, memberships} -> Changes.publish(memberships)
      {:returned, source} -> Sync.refresh_source(source)
      _ -> :ok
    end

    # TODO: Reduce repeated group discovery. See scaling.md.
    #
    # Investigate looking up the creator when the bot joins and notifying
    # only that user's sessions. Account for ownership transfers and keep
    # verifying ownership when connecting a group.
    Phoenix.PubSub.broadcast(Lex.PubSub, @topic, {__MODULE__, :groups_changed})
  end
end
