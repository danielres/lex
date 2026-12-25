defmodule Lex.Topics.Tagging.Relevancy do
  alias Lex.Accounts.MemberProfile
  alias Lex.Items.Item
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  require Ash.Query

  def for_topic(topic, kind, scope) do
    query =
      Tagging
      |> Ash.Query.for_read(:list, %{}, scope: scope)
      |> Ash.Query.filter(topic_id == ^topic.id)
      |> load_targets(kind)

    with {:ok, taggings} <- Ash.read(query, scope: scope) do
      groups =
        for {target, ratings} when not is_nil(target) <- Enum.group_by(taggings, &target/1) do
          %{target: target, title: title(target), average_relevancy: average_relevancy(ratings)}
        end

      {:ok, Enum.sort_by(groups, &relevancy_order(&1.average_relevancy, &1.target))}
    end
  end

  defp load_targets(query, :pages) do
    pages = Ash.Query.select(Page, [:name, :slug])
    query |> Ash.Query.filter(taggable_type == "page") |> Ash.Query.load(tagged_page: pages)
  end

  defp load_targets(query, :items) do
    items = Ash.Query.select(Item, [:title])
    query |> Ash.Query.filter(taggable_type == "item") |> Ash.Query.load(tagged_item: items)
  end

  defp target(%Tagging{taggable_type: "page"} = tagging), do: tagging.tagged_page
  defp target(%Tagging{taggable_type: "item"} = tagging), do: tagging.tagged_item

  defp title(%Item{} = item), do: item.title
  defp title(resource), do: resource.name

  def list(%type{} = target, scope) when type in [Item, Page] do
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
      %{topic: topic, taggings: ratings, average_relevancy: average_relevancy(ratings)}
    end)
    |> Enum.sort_by(&relevancy_order(&1.average_relevancy, &1.topic))
  end

  defp relevancy_order(average, resource),
    do: {-average, String.downcase(title(resource)), resource.id}

  defp average_relevancy(ratings) do
    Enum.sum_by(ratings, & &1.dimensions["relevancy"]) / length(ratings)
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

  def set(%type{} = target, topic_id, relevancy, scope) when type in [Item, Page] do
    attrs = %{target_attribute(target) => target.id, topic_id: topic_id, relevancy: relevancy}
    Ash.create(Tagging, attrs, action: :set_relevancy, scope: scope)
  end

  def set(%Tagging{} = tagging, topic_id, relevancy, scope) do
    attrs = %{topic_id: topic_id, relevancy: relevancy}
    Ash.update(tagging, attrs, action: :update_relevancy, scope: scope)
  end

  def remove(target, %Tagging{} = tagging, scope) do
    if Map.fetch!(tagging, target_attribute(target)) == target.id do
      Tagging.remove(tagging, scope: scope)
    else
      {:error, :wrong_target}
    end
  end

  defp target_attribute(%Item{}), do: :tagged_item_id
  defp target_attribute(%Page{}), do: :tagged_page_id
end
