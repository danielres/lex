defmodule Lex.UpdatesTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Updates
  alias Lex.Wiki.Page

  test "groups renames and keeps wiki creation separate from later revisions" do
    scope = create_scope()

    topic = Ash.create!(Topic, %{name: "First"}, action: :create, scope: scope)
    topic = Ash.update!(topic, %{name: "Second"}, action: :rename, scope: scope)
    Ash.update!(topic, %{name: "Third"}, action: :rename, scope: scope)

    page = Ash.create!(Page, %{name: "Guide"}, action: :create, scope: scope)

    assert :ok =
             Lex.DataCase.save_page_revision(
               scope,
               page,
               %{lexical_state: %{}, search_text: ""},
               nil
             )

    assert :ok =
             Lex.DataCase.save_page_revision(
               scope,
               page,
               %{lexical_state: %{"root" => %{}}, search_text: ""},
               nil
             )

    Ash.update!(page, %{name: "New Guide"}, action: :rename, scope: scope)

    entries = Updates.recent(scope)

    membership_id = scope.membership.id

    assert [%{before: "First", after: "Third", credited_membership_ids: [^membership_id]}] =
             Enum.filter(entries, &(&1.target.id == topic.id and &1.kind == :renamed))

    assert [%{kind: :renamed}, %{kind: :updated, revision: 2}, %{kind: :created}] =
             Enum.filter(entries, &(&1.target.id == page.id))
  end

  test "access grants stay private while joins are visible" do
    scope = create_scope()
    viewer = create_user("Viewer")
    viewer_scope = grant_access(scope, viewer)
    {:ok, viewer_membership} = Membership.join(viewer_scope, "Viewer")
    viewer_scope = %{viewer_scope | membership: viewer_membership}

    invitee = create_user("Invitee")
    invitee_scope = grant_access(scope, invitee)

    before_join = Updates.recent(viewer_scope)
    assert {:ok, member} = Membership.join(invitee_scope, "Invitee")

    for viewer <- [scope, viewer_scope] do
      entries = Enum.filter(Updates.recent(viewer), &(&1.target.id == member.id))
      assert [%{kind: :joined}] = entries
    end

    refute Enum.any?(before_join, &(&1.target.id == member.id))
  end

  test "the feed is scoped to the current space and deleted topics leave it" do
    scope = create_scope()
    other_scope = create_scope("Another Space", scope.user)
    topic = Ash.create!(Topic, %{name: "Topic"}, action: :create, scope: scope)

    assert Enum.any?(Updates.recent(scope), &(&1.target.id == topic.id))
    refute Enum.any?(Updates.recent(other_scope), &(&1.target.id == topic.id))

    Ash.destroy!(topic, scope: scope)

    refute Enum.any?(Updates.recent(scope), &(&1.target.id == topic.id))
  end
end
