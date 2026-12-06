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

  test "invitations remain owner-only after acceptance, while joins are visible" do
    scope = create_scope()
    viewer = create_user("Viewer")
    {:ok, invitation} = Membership.invite(scope, viewer.id)
    viewer_scope = %{scope | user: viewer, membership: invitation}
    {:ok, viewer_membership} = Membership.accept(viewer_scope, invitation, "Viewer")
    viewer_scope = %{viewer_scope | membership: viewer_membership}

    invitee = create_user("Invitee")
    {:ok, invitation} = Membership.invite(scope, invitee.id)
    invitee_scope = %{scope | user: invitee, membership: invitation}

    matching_entries = fn current_scope ->
      current_scope |> Updates.recent() |> Enum.filter(&(&1.target.id == invitation.id))
    end

    assert [%{kind: :invited}] = matching_entries.(scope)
    assert [] = matching_entries.(viewer_scope)
    assert {:ok, _} = Membership.accept(invitee_scope, invitation, "Invitee")
    assert [%{kind: :joined}, %{kind: :invited}] = matching_entries.(scope)
    assert [%{kind: :joined}] = matching_entries.(viewer_scope)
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
