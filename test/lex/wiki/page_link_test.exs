defmodule Lex.Wiki.PageLinkTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.Page.Links.Lexical
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageLink
  alias Lex.Wiki.PageRevision

  setup do
    {:ok, scope: create_scope()}
  end

  test "wiki subscribers receive page and link updates only from their space", %{scope: scope} do
    other_scope = create_scope("Other Space", create_user("Other Owner"))
    :ok = Lex.Wiki.subscribe(scope)

    for space_scope <- [other_scope, scope] do
      source = Page.ensure!(space_scope, "Source")
      target = Page.ensure!(space_scope, "Target")
      assert :ok = save_links(space_scope, source, [target.id])
    end

    space_id = scope.space.id
    other_space_id = other_scope.space.id

    for resource <- [Page, PageDocument, PageRevision, PageLink] do
      assert_receive %Ash.Notifier.Notification{resource: ^resource, data: %{space_id: ^space_id}}
    end

    refute_received %Ash.Notifier.Notification{data: %{space_id: ^other_space_id}}
  end

  test "indexes distinct links to existing pages in the same space", %{scope: scope} do
    source = Page.ensure!(scope, "Source")
    target = Page.ensure!(scope, "Target")
    other_scope = create_scope("Other Space", create_user("Other Owner"))
    other_page = Page.ensure!(other_scope, "Other Page")

    assert :ok =
             save_links(scope, source, [
               target.id,
               target.id,
               source.id,
               other_page.id,
               Ecto.UUID.generate(),
               "invalid"
             ])

    assert [%Page{id: id}] = Ash.load!(source, :outgoing_links, scope: scope).outgoing_links
    assert id == target.id
    assert Page.has_backlinks?(scope, target.id)
    refute Page.has_backlinks?(other_scope, target.id)
    assert {:ok, [%Page{id: id}], false} = Page.backlinks(scope, target.id)
    assert id == source.id
    assert Ash.load!(other_page, :backlinks, scope: other_scope).backlinks == []
    assert {:error, _error} = Page.backlinks(other_scope, target.id)

    assert :ok = save_links(scope, source, [])
    refute Page.has_backlinks?(scope, target.id)
    assert {:ok, [], false} = Page.backlinks(scope, target.id)
  end

  test "uses the latest save, including restores, and resolves current titles", %{scope: scope} do
    source = Page.ensure!(scope, "Source")
    target = Page.ensure!(scope, "Target")
    assert :ok = save_links(scope, source, [target.id])
    [original] = PageRevision.list!(scope, source)

    assert :ok = save_links(scope, source, [])
    assert {:error, _error} = save_links(scope, source, [target.id], Ecto.UUID.generate())
    assert {:ok, [], false} = Page.backlinks(scope, target.id)
    assert :ok = save_links(scope, source, [target.id], original.id)

    Page.rename!(source, "Renamed Source", scope: scope)
    Page.rename!(target, "Renamed Target", scope: scope)
    assert {:ok, [%Page{name: "Renamed Source"}], false} = Page.backlinks(scope, target.id)

    assert [%Page{name: "Renamed Target"}] =
             Ash.load!(source, :outgoing_links, scope: scope).outgoing_links
  end

  test "loads topic backlinks and hides disabled profiles in both directions", %{scope: scope} do
    target = Page.ensure!(scope, "Target")
    topic = Ash.create!(Topic, %{name: "Topic Source"}, action: :create, scope: scope)
    {:ok, topic_page} = Page.description(scope, topic)
    user = create_user("Member")
    {:ok, invitation} = Membership.invite(scope, user.id)
    member_scope = %{scope | user: user, membership: invitation}
    {:ok, membership} = Membership.accept(member_scope, invitation, "Member")
    member_scope = %{member_scope | membership: membership}
    {:ok, profile} = Page.description(scope, membership)

    assert :ok = save_links(scope, topic_page, [target.id])
    assert :ok = save_links(member_scope, profile, [target.id])
    assert :ok = save_links(scope, target, [profile.id])
    assert {:ok, sources, false} = Page.backlinks(scope, target.id)
    assert Enum.sort(Enum.map(sources, & &1.id)) == Enum.sort([topic_page.id, profile.id])

    assert {:ok, _membership} = Membership.disable(scope, membership)

    assert {:ok, [%Page{topic: %Topic{name: "Topic Source"}}], false} =
             Page.backlinks(scope, target.id)

    assert Ash.load!(target, :outgoing_links, scope: scope).outgoing_links == []
    assert :ok = save_links(scope, topic_page, [])
    refute Page.has_backlinks?(scope, target.id)
  end

  test "deleting either endpoint removes its links", %{scope: scope} do
    source = Page.ensure!(scope, "Source")
    target = Page.ensure!(scope, "Target")
    other = Page.ensure!(scope, "Other")
    assert :ok = save_links(scope, source, [target.id])
    assert :ok = save_links(scope, target, [other.id])
    Ash.destroy!(target, scope: scope)

    assert Ash.read!(PageLink, scope: scope, authorize?: false) == []
  end

  test "paginates visible sources in stable ID order", %{scope: scope} do
    target = Page.ensure!(scope, "Target")

    ids =
      for index <- 1..26 do
        source = Page.ensure!(scope, "Source #{index}")
        assert :ok = save_links(scope, source, [target.id])
        source.id
      end

    assert {:ok, first, true} = Page.backlinks(scope, target.id)
    assert length(first) == 25
    assert {:ok, [last], false} = Page.backlinks(scope, target.id, List.last(first).id)
    assert Enum.map(first ++ [last], & &1.id) == Enum.sort(ids)
  end

  test "saves edits and keeps the previous index when refreshing links fails", %{scope: scope} do
    source = Page.ensure!(scope, "Source")
    previous = Page.ensure!(scope, "Previous Target")
    current = Page.ensure!(scope, "Current Target")
    assert :ok = save_links(scope, source, [previous.id])
    :ok = Lex.Wiki.subscribe(scope)

    Repo.query!("ALTER TABLE page_links ADD CONSTRAINT reject_page_link CHECK (false) NOT VALID")

    unchanged_log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert :ok = save_links(scope, source, [previous.id])
      end)

    refute unchanged_log =~ "Could not refresh links for page #{source.id}"

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert :ok = save_links(scope, source, [current.id])
      end)

    assert log =~ "Could not refresh links for page #{source.id}"
    refute_received %Ash.Notifier.Notification{resource: PageLink}
    assert {:ok, %{lexical_state: state}} = PageDocument.get_content(scope, source, "main")
    assert Lexical.target_ids(state) == MapSet.new([current.id])
    assert [%PageRevision{lexical_state: ^state} | _] = PageRevision.list!(scope, source)

    previous_id = previous.id

    assert [%Page{id: ^previous_id}] =
             Ash.load!(source, :outgoing_links, scope: scope).outgoing_links
  end

  defp save_links(scope, source, targets, restored_from_revision_id \\ nil) do
    links = Enum.map(targets, &%{"type" => "wiki-link", "pageId" => &1})
    state = %{"root" => %{"children" => [%{"type" => "paragraph", "children" => links}]}}

    save_page_revision(
      scope,
      source,
      %{lexical_state: state, search_text: ""},
      restored_from_revision_id
    )
  end
end
