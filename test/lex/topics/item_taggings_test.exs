defmodule Lex.Topics.ItemTaggingsTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Items.Item
  alias Lex.Topics.Tagging
  alias Lex.Topics.Tagging.ItemTaggings
  alias Lex.Topics.Topic

  test "members can revise their own tagging and see the updated average relevancy" do
    owner = create_scope()
    member = join_space(owner)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: owner)
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)

    assert {:ok, first} = ItemTaggings.set(item, topic.id, 4, owner)
    assert first.tagged_by_membership_id == owner.membership.id
    assert {:ok, _tagging} = ItemTaggings.set(item, topic.id, 7, member)
    assert {:ok, revised} = ItemTaggings.set(item, topic.id, 2, owner)
    assert revised.id == first.id

    assert {:ok, %{groups: [%{average_relevancy: 4.5, taggings: [_, _]}]}} =
             ItemTaggings.list(item, member)

    assert {:error, %Ash.Error.Forbidden{}} = ItemTaggings.remove(item, first, member)
    assert {:ok, _tagging} = ItemTaggings.remove(item, revised, owner)
    assert {:ok, %{groups: [%{average_relevancy: 7.0}]}} = ItemTaggings.list(item, member)
    assert Ash.load!(topic, :tagged_member_count, scope: owner).tagged_member_count == 0
  end

  test "taggings require a valid rating and same-space targets, and cascade with the item" do
    owner = create_scope()
    other = create_scope("Other Space", owner.user)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: owner)
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: owner)
    other_topic = Ash.create!(Topic, %{name: "Gardening"}, scope: other)

    assert {:error, _error} = ItemTaggings.set(item, other_topic.id, 5, owner)
    assert {:error, _error} = ItemTaggings.set(item, other_topic.id, 5, other)
    assert {:error, _error} = ItemTaggings.set(item, topic.id, 0, owner)
    assert {:error, _error} = ItemTaggings.set(item, topic.id, 11, owner)
    assert {:ok, tagging} = ItemTaggings.set(item, topic.id, 10, owner)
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
