defmodule Lex.Topics.Tagging.RelevancyTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Items.Item
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  for kind <- [:item, :page] do
    test "#{kind}: members can revise their own tagging and see the updated average relevancy" do
      owner = create_scope()
      member = join_space(owner)
      target = create_target(unquote(kind), owner)
      topic = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)

      assert {:ok, first} = Tagging.Relevancy.set(target, topic.id, 4, owner)
      assert first.tagged_by_membership_id == owner.membership.id
      assert {:ok, _tagging} = Tagging.Relevancy.set(target, topic.id, 7, member)
      assert {:ok, revised} = Tagging.Relevancy.set(target, topic.id, 2, owner)
      assert revised.id == first.id

      assert {:ok, %{groups: [%{average_relevancy: 4.5, taggings: [_, _]}]}} =
               Tagging.Relevancy.list(target, member)

      assert {:error, %Ash.Error.Forbidden{}} = Tagging.Relevancy.remove(target, first, member)
      assert {:ok, _tagging} = Tagging.Relevancy.remove(target, revised, owner)

      assert {:ok, %{groups: [%{average_relevancy: 7.0}]}} =
               Tagging.Relevancy.list(target, member)

      assert Ash.load!(topic, :tagged_member_count, scope: owner).tagged_member_count == 0
    end

    test "#{kind}: editing changes the topic and rating together without overwriting another rating" do
      scope = create_scope()
      member = join_space(scope)
      target = create_target(unquote(kind), scope)
      first = Ash.create!(Topic, %{name: "Cycling"}, scope: scope)
      second = Ash.create!(Topic, %{name: "Hiking"}, scope: scope)
      taken = Ash.create!(Topic, %{name: "Running"}, scope: scope)
      assert {:ok, rating} = Tagging.Relevancy.set(target, first.id, 4, scope)
      assert {:ok, _} = Tagging.Relevancy.set(target, taken.id, 6, scope)
      assert {:ok, %{groups: groups}} = Tagging.Relevancy.list(target, scope)
      assert {:ok, [choice]} = Tagging.Relevancy.available_topics(groups, scope)
      assert choice.id == second.id

      assert {:error, %Ash.Error.Forbidden{}} =
               Tagging.Relevancy.set(rating, second.id, 8, member)

      assert {:error, _} = Tagging.Relevancy.set(rating, taken.id, 8, scope)
      assert {:ok, updated} = Tagging.Relevancy.set(rating, second.id, 8, scope)
      assert updated.id == rating.id
      assert updated.topic_id == second.id
      assert updated.dimensions == %{"relevancy" => 8}
    end

    test "#{kind}: taggings require a valid rating and same-space targets, and cascade with the target" do
      owner = create_scope()
      other = create_scope("Other Space", owner.user)
      target = create_target(unquote(kind), owner)
      topic = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)
      other_topic = Ash.create!(Topic, %{name: "Gardening"}, scope: other)

      assert {:error, _error} = Tagging.Relevancy.set(target, other_topic.id, 5, owner)
      assert {:error, _error} = Tagging.Relevancy.set(target, other_topic.id, 5, other)
      assert {:error, _error} = Tagging.Relevancy.set(target, topic.id, 0, owner)
      assert {:error, _error} = Tagging.Relevancy.set(target, topic.id, 11, owner)
      assert {:ok, tagging} = Tagging.Relevancy.set(target, topic.id, 10, owner)
      assert :ok = Ash.destroy(target, scope: owner)
      assert {:ok, nil} = Ash.get(Tagging, tagging.id, scope: owner, not_found_error?: false)
    end
  end

  test "a rating requires exactly one target" do
    scope = create_scope()
    item = create_target(:item, scope)
    page = create_target(:page, scope)
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: scope)
    attrs = %{topic_id: topic.id, relevancy: 4}

    assert {:error, _} = Ash.create(Tagging, attrs, action: :set_relevancy, scope: scope)

    both = Map.merge(attrs, %{tagged_item_id: item.id, tagged_page_id: page.id})
    assert {:error, _} = Ash.create(Tagging, both, action: :set_relevancy, scope: scope)
  end

  test "moving a page rating notifies both topics and the page" do
    scope = create_scope()
    page = create_target(:page, scope)
    first = Ash.create!(Topic, %{name: "Cycling"}, scope: scope)
    second = Ash.create!(Topic, %{name: "Hiking"}, scope: scope)
    assert {:ok, rating} = Tagging.Relevancy.set(page, first.id, 4, scope)
    assert rating.tagged_page_id == page.id
    assert rating.taggable_type == "page"
    assert rating.taggable_id == page.id

    for target <- [page, first, second] do
      :ok = Phoenix.PubSub.subscribe(Lex.PubSub, Tagging.pub_sub_topic(target))
    end

    assert {:ok, _} = Tagging.Relevancy.set(rating, second.id, 8, scope)

    for _ <- 1..3 do
      assert_receive %Ash.Notifier.Notification{
        resource: Tagging,
        action: %{name: :update_relevancy}
      }
    end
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

  test "topic pages and items are ranked separately by average relevancy then title" do
    owner = create_scope()
    member = join_space(owner)
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)
    routes = Page.ensure!(owner, "Routes")
    bikes = Page.ensure!(owner, "Bikes")
    races = Page.ensure!(owner, "Races")

    assert {:ok, _} = Tagging.Relevancy.set(routes, topic.id, 10, owner)
    assert {:ok, _} = Tagging.Relevancy.set(routes, topic.id, 3, member)
    assert {:ok, _} = Tagging.Relevancy.set(bikes, topic.id, 7, owner)
    assert {:ok, _} = Tagging.Relevancy.set(races, topic.id, 7, owner)
    alice = create_target(:item, owner)
    bob = Ash.create!(Item, %{preset_key: "contact", title: "Bob"}, scope: owner)
    assert {:ok, _} = Tagging.Relevancy.set(alice, topic.id, 9, owner)
    assert {:ok, _} = Tagging.Relevancy.set(alice, topic.id, 2, member)
    assert {:ok, _} = Tagging.Relevancy.set(bob, topic.id, 6, member)

    assert {:ok, pages} = Tagging.Relevancy.for_topic(topic, :pages, member)
    assert {:ok, items} = Tagging.Relevancy.for_topic(topic, :items, member)

    assert Enum.map(pages, &{&1.title, &1.average_relevancy}) ==
             [{"Bikes", 7.0}, {"Races", 7.0}, {"Routes", 6.5}]

    assert Enum.map(items, &{&1.title, &1.average_relevancy}) == [{"Bob", 6.0}, {"Alice", 5.5}]
  end

  test "a page counts once per topic even when members rate it separately" do
    owner = create_scope()
    member = join_space(owner)
    page = create_target(:page, owner)
    cycling = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)
    hiking = Ash.create!(Topic, %{name: "Hiking"}, scope: owner)

    counts = fn ->
      Map.new(Topic.list_for_graph!(member), &{&1.name, &1.tagged_page_count})
    end

    assert {:ok, first} = Tagging.Relevancy.set(page, cycling.id, 4, owner)
    assert {:ok, second} = Tagging.Relevancy.set(page, cycling.id, 7, member)
    assert counts.() == %{"Cycling" => 1, "Hiking" => 0}
    assert {:ok, _} = Tagging.Relevancy.set(first, hiking.id, 4, owner)
    assert counts.() == %{"Cycling" => 1, "Hiking" => 1}
    assert {:ok, _} = Tagging.Relevancy.remove(page, second, member)
    assert counts.() == %{"Cycling" => 0, "Hiking" => 1}
  end

  defp create_target(:item, scope),
    do: Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)

  defp create_target(:page, scope), do: Page.ensure!(scope, "Cycling routes")

  defp join_space(owner) do
    user = create_user("Member")
    {:ok, invitation} = Membership.invite(owner, user.id)
    scope = %{owner | user: user, membership: invitation}
    {:ok, membership} = Membership.accept(scope, invitation, user.display_name)
    %{scope | membership: membership}
  end
end
