defmodule Lex.Topics.Tagging.RelevancyTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Items.Item
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic

  test "members can revise their own tagging and see the updated average relevancy" do
    owner = create_scope()
    member = join_space(owner)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: owner)
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)

    assert {:ok, first} = Tagging.Relevancy.set(item, topic.id, 4, owner)
    assert first.tagged_by_membership_id == owner.membership.id
    assert {:ok, _tagging} = Tagging.Relevancy.set(item, topic.id, 7, member)
    assert {:ok, revised} = Tagging.Relevancy.set(item, topic.id, 2, owner)
    assert revised.id == first.id

    assert {:ok, %{groups: [%{average_relevancy: 4.5, taggings: [_, _]}]}} =
             Tagging.Relevancy.list(item, member)

    assert {:error, %Ash.Error.Forbidden{}} = Tagging.Relevancy.remove(item, first, member)
    assert {:ok, _tagging} = Tagging.Relevancy.remove(item, revised, owner)
    assert {:ok, %{groups: [%{average_relevancy: 7.0}]}} = Tagging.Relevancy.list(item, member)
    assert Ash.load!(topic, :tagged_member_count, scope: owner).tagged_member_count == 0
  end

  test "editing changes the topic and rating together without overwriting another rating" do
    scope = create_scope()
    member = join_space(scope)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    first = Ash.create!(Topic, %{name: "Cycling"}, scope: scope)
    second = Ash.create!(Topic, %{name: "Hiking"}, scope: scope)
    taken = Ash.create!(Topic, %{name: "Running"}, scope: scope)
    assert {:ok, rating} = Tagging.Relevancy.set(item, first.id, 4, scope)
    assert {:ok, _} = Tagging.Relevancy.set(item, taken.id, 6, scope)
    assert {:ok, %{groups: groups}} = Tagging.Relevancy.list(item, scope)
    assert {:ok, [choice]} = Tagging.Relevancy.available_topics(groups, scope)
    assert choice.id == second.id

    assert {:error, %Ash.Error.Forbidden{}} = Tagging.Relevancy.set(rating, second.id, 8, member)
    assert {:error, _} = Tagging.Relevancy.set(rating, taken.id, 8, scope)
    assert {:ok, updated} = Tagging.Relevancy.set(rating, second.id, 8, scope)
    assert updated.id == rating.id
    assert updated.topic_id == second.id
    assert updated.dimensions == %{"relevancy" => 8}
  end

  test "topic counts distinguish items from members and count each item once" do
    owner = create_scope()
    member = join_space(owner)
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)
    first = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: owner)
    second = Ash.create!(Item, %{preset_key: "contact", title: "Bob"}, scope: owner)

    counts = fn ->
      [topic] = Topic.list_for_graph!(member)
      {topic.tagged_item_count, topic.tagged_member_count}
    end

    assert counts.() == {0, 0}
    assert {:ok, rating} = Tagging.Relevancy.set(first, topic.id, 4, owner)
    assert {:ok, other} = Tagging.Relevancy.set(first, topic.id, 7, member)
    assert counts.() == {1, 0}
    assert {:ok, _} = Tagging.Relevancy.set(second, topic.id, 5, owner)
    assert counts.() == {2, 0}
    assert {:ok, _} = Tagging.Relevancy.remove(first, rating, owner)
    assert counts.() == {2, 0}
    assert {:ok, _} = Tagging.Relevancy.remove(first, other, member)
    assert counts.() == {1, 0}
    assert :ok = Ash.destroy(second, scope: owner)
    assert counts.() == {0, 0}
  end

  test "taggings require a valid rating and same-space targets, and cascade with the item" do
    owner = create_scope()
    other = create_scope("Other Space", owner.user)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: owner)
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)
    other_topic = Ash.create!(Topic, %{name: "Gardening"}, scope: other)

    assert {:error, _error} = Tagging.Relevancy.set(item, other_topic.id, 5, owner)
    assert {:error, _error} = Tagging.Relevancy.set(item, other_topic.id, 5, other)
    assert {:error, _error} = Tagging.Relevancy.set(item, topic.id, 0, owner)
    assert {:error, _error} = Tagging.Relevancy.set(item, topic.id, 11, owner)
    assert {:ok, tagging} = Tagging.Relevancy.set(item, topic.id, 10, owner)
    assert :ok = Ash.destroy(item, scope: owner)
    assert {:ok, nil} = Ash.get(Tagging, tagging.id, scope: owner, not_found_error?: false)
  end

  defp join_space(owner) do
    user = create_user("Member")
    {:ok, invitation} = Membership.invite(owner, user.id)
    scope = %{owner | user: user, membership: invitation}
    {:ok, membership} = Membership.accept(scope, invitation, user.display_name)
    %{scope | membership: membership}
  end
end
