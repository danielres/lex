defmodule Lex.Topics.Tagging.Item do
  alias Lex.Accounts.MemberProfile
  alias Lex.Items
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic

  def list(%Items.Item{} = item, scope) do
    with {:ok, taggings} <- Tagging.for_target(item, scope: scope) do
      groups =
        taggings
        |> Enum.group_by(& &1.topic)
        |> Enum.map(fn {topic, taggings} ->
          taggings = Enum.sort_by(taggings, &{-&1.dimensions["relevancy"], &1.id})

          average_relevancy =
            Enum.sum_by(taggings, & &1.dimensions["relevancy"]) / length(taggings)

          %{topic: topic, taggings: taggings, average_relevancy: average_relevancy}
        end)
        |> Enum.sort_by(&{-&1.average_relevancy, String.downcase(&1.topic.name), &1.topic.id})

      authors =
        scope
        |> MemberProfile.resolve_by_membership_ids(
          Enum.map(taggings, & &1.tagged_by_membership_id)
          |> Enum.uniq()
        )

      {:ok, %{groups: groups, authors: authors}}
    end
  end

  def available_topics(groups, scope, editing \\ nil) do
    tagged_topic_ids =
      for group <- groups,
          is_nil(editing) or group.topic.id != editing.topic_id,
          Enum.any?(group.taggings, &(&1.tagged_by_membership_id == scope.membership.id)),
          into: MapSet.new(),
          do: group.topic.id

    with {:ok, topics} <- Ash.read(Topic, scope: scope) do
      {:ok, Enum.reject(topics, &MapSet.member?(tagged_topic_ids, &1.id))}
    end
  end

  def set(%Items.Item{id: id}, topic_id, relevancy, scope) do
    attrs = %{tagged_item_id: id, topic_id: topic_id, relevancy: relevancy}
    Ash.create(Tagging, attrs, action: :tag_item, scope: scope)
  end

  def set(%Tagging{} = tagging, topic_id, relevancy, scope) do
    attrs = %{topic_id: topic_id, relevancy: relevancy}
    Ash.update(tagging, attrs, action: :update_item, scope: scope)
  end

  def remove(%Items.Item{} = item, %Tagging{tagged_item_id: id} = tagging, scope)
      when id == item.id do
    Tagging.remove(tagging, scope: scope)
  end
end
