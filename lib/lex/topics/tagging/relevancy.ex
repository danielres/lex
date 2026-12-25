defmodule Lex.Topics.Tagging.Relevancy do
  alias Lex.Accounts.MemberProfile
  alias Lex.Items
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic

  def list(%Items.Item{} = target, scope) do
    with {:ok, taggings} <- Tagging.for_target(target, scope: scope) do
      author_ids = taggings |> Enum.map(& &1.tagged_by_membership_id) |> Enum.uniq()
      authors = scope |> MemberProfile.resolve_by_membership_ids(author_ids)

      {:ok, %{groups: group_by_topic(taggings), authors: authors}}
    end
  end

  defp group_by_topic(taggings) do
    taggings
    |> Enum.group_by(& &1.topic)
    |> Enum.map(fn {topic, ratings} ->
      ratings = Enum.sort_by(ratings, &{-&1.dimensions["relevancy"], &1.id})
      average = Enum.sum_by(ratings, & &1.dimensions["relevancy"]) / length(ratings)

      %{topic: topic, taggings: ratings, average_relevancy: average}
    end)
    |> Enum.sort_by(&{-&1.average_relevancy, String.downcase(&1.topic.name), &1.topic.id})
  end

  def available_topics(groups, scope) do
    tagged_topic_ids =
      for group <- groups,
          Enum.any?(group.taggings, &(&1.tagged_by_membership_id == scope.membership.id)),
          into: MapSet.new(),
          do: group.topic.id

    with {:ok, topics} <- Ash.read(Topic, scope: scope) do
      {:ok, Enum.reject(topics, &MapSet.member?(tagged_topic_ids, &1.id))}
    end
  end

  def set(%Items.Item{id: id}, topic_id, relevancy, scope) do
    attrs = %{tagged_item_id: id, topic_id: topic_id, relevancy: relevancy}
    Ash.create(Tagging, attrs, action: :set_relevancy, scope: scope)
  end

  def set(%Tagging{} = tagging, topic_id, relevancy, scope) do
    attrs = %{topic_id: topic_id, relevancy: relevancy}
    Ash.update(tagging, attrs, action: :update_relevancy, scope: scope)
  end

  def remove(%Items.Item{id: id}, %Tagging{tagged_item_id: id} = tagging, scope) do
    Tagging.remove(tagging, scope: scope)
  end
end
