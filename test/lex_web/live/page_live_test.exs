defmodule LexWeb.PageLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Collaboration
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageRevision
  alias Yex.Sync.SharedDoc

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "a direct visit offers to create a missing page with a title", %{conn: conn, scope: scope} do
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/new-page")

    assert has_element?(view, "[data-testid='missing-page']")
    assert has_element?(view, "[data-testid='page-creation-form']")
    assert has_element?(view, "[data-testid='page-slug-preview']", "wiki/new-page")
    assert Page.list!(scope: scope) == []

    view
    |> form("[data-testid='page-creation-form']", page: %{name: "Different Page"})
    |> render_change()

    assert has_element?(view, "[data-testid='page-slug-preview']", "wiki/different-page")

    view
    |> form("[data-testid='page-creation-form']", page: %{name: ""})
    |> render_change()

    refute has_element?(view, "[data-testid='page-slug-preview']")

    view
    |> form("[data-testid='page-creation-form']", page: %{name: "No"})
    |> render_change()

    refute has_element?(view, "[data-testid='page-slug-preview']")

    view
    |> form("[data-testid='page-creation-form']", page: %{name: "A Better Title"})
    |> render_submit()

    assert_redirect(view, ~p"/test-space/wiki/a-better-title")
    assert [%{name: "A Better Title", slug: "a-better-title"}] = Page.list!(scope: scope)
  end

  test "redirects a noncanonical page URL to its canonical slug", %{conn: conn} do
    path = ~p"/test-space/wiki/#{"Été à l'assemblée"}"
    canonical_path = ~p"/test-space/wiki/été-à-l-assemblée"

    result = live(conn, path)
    assert {:error, {:live_redirect, %{to: ^canonical_path}}} = result

    assert {:ok, view, _html} = follow_redirect(result, conn, canonical_path)
    assert has_element?(view, "[data-testid='missing-page']")

    assert has_element?(
             view,
             "[data-testid='page-creation-form'] input[value=\"Été à l'assemblée\"]"
           )
  end

  test "preserves revision routes when canonicalizing a page URL", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")

    revisions_path = ~p"/test-space/wiki/Home/versions"
    canonical_revisions_path = ~p"/test-space/wiki/home/versions"

    assert {:error, {:live_redirect, %{to: ^canonical_revisions_path}}} =
             live(conn, revisions_path)

    revision_path = ~p"/test-space/wiki/Home/versions/3"
    canonical_revision_path = ~p"/test-space/wiki/home/versions/3"

    assert {:error, {:live_redirect, %{to: ^canonical_revision_path}}} =
             live(conn, revision_path)
  end

  test "revision routes require an existing page", %{conn: conn, scope: scope} do
    canonical_error =
      assert_raise Ash.Error.Query.NotFound, fn ->
        get(conn, "/test-space/wiki/missing/versions")
      end

    noncanonical_error =
      assert_raise Ash.Error.Query.NotFound, fn ->
        get(conn, "/test-space/wiki/Missing/versions")
      end

    assert Plug.Exception.status(canonical_error) == 404
    assert Plug.Exception.status(noncanonical_error) == 404
    assert Page.list!(scope: scope) == []
  end

  test "members without page editing privileges can read but cannot edit or create pages", %{
    conn: conn,
    scope: scope
  } do
    page = scope |> Page.ensure!("Existing Page")
    member = create_user("Reader")
    member_scope = scope |> add_member(member, "Reader")
    conn = conn |> recycle() |> log_in_user(member)

    assert {:ok, fetched_page} = member_scope |> Page.fetch_by_slug(page.slug)
    assert fetched_page.id == page.id
    assert {:error, _error} = member_scope |> Page.ensure("Forbidden Page")
    assert {:error, _error} = Page.rename(page, "Forbidden Rename", scope: member_scope)

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/#{page.slug}")

    refute has_element?(view, "[data-testid='editing-toggle']")
    assert has_element?(view, "[data-testid='page-editor'][data-editable='false']")

    refute has_element?(view, "[data-testid='rename-start']")
    refute has_element?(view, "[data-testid='page-delete']")
    render_click(view, "delete:confirm", %{"id" => page.id})
    render_click(view, "rename:start")
    refute has_element?(view, "[data-testid='rename-form']")

    render_hook(view, "rename:change", %{
      "rename" => %{"name" => "Forbidden Rename"}
    })

    render_hook(view, "rename:save", %{
      "rename" => %{"name" => "Forbidden Rename"}
    })

    assert Page.get!(page.id, scope: member_scope).name == "Existing Page"

    missing_conn = conn |> recycle() |> log_in_user(member)
    {:ok, missing_view, _html} = live(missing_conn, ~p"/test-space/wiki/missing-page")

    assert has_element?(missing_view, "[data-testid='missing-page']", "doesn’t exist")
    assert has_element?(missing_view, "[data-testid='missing-page']", "don’t have permission")
    refute has_element?(missing_view, "[data-testid='page-creation-form']")
  end

  test "removes a disabled member from a connected page", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Home")
    member = create_user("Connected Member")
    member_scope = scope |> add_member(member, "Connected Member")
    conn = conn |> recycle() |> log_in_user(member)

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    assert has_element?(view, "[data-testid='page-editor'][data-document-id='#{page.id}']")
    view_pid = view.pid
    monitor = Process.monitor(view_pid)

    assert {:ok, _membership} = scope |> Membership.disable(member_scope.membership)
    assert_redirect(view, ~p"/")
    assert_receive {:DOWN, ^monitor, :process, ^view_pid, _reason}
  end

  test "refreshes privileges for a connected member", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    member = create_user("Connected Editor")
    member_scope = scope |> add_member(member, "Connected Editor")

    {:ok, membership} =
      scope |> Membership.set_privileges(member_scope.membership, [:author_shared_content])

    conn = conn |> recycle() |> log_in_user(member)

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    enable_editing(view)
    assert has_element?(view, "[data-testid='page-editor'][data-editable='true']")

    assert {:ok, _membership} =
             scope |> Membership.set_privileges(membership, [])

    refute has_element?(view, "[data-testid='editing-toggle']")
    assert has_element?(view, "[data-testid='page-editor'][data-editable='false']")
  end

  test "preloads page references and creates missing link targets", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    wiki_page = scope |> Page.ensure!("Summer Activities")
    topic = Ash.create!(Topic, %{name: "Summer Activities"}, action: :create, scope: scope)
    profile = scope |> add_member(create_user("Profile Account"), "Summer Member")
    {:ok, topic_page} = scope |> Page.description(topic)
    {:ok, member_page} = scope |> Page.description(profile.membership)
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    targets = editor_link_targets(view)

    for {id, kind, path, title, slug} <- [
          {wiki_page.id, "wiki", "/test-space/wiki/summer-activities", "Summer Activities",
           "summer-activities"},
          {topic_page.id, "topic", "/test-space/topics/summer-activities", "Summer Activities",
           "summer-activities"},
          {member_page.id, "member", "/test-space/members/summer-member", "Summer Member",
           "summer-member"}
        ] do
      assert %{"id" => ^id, "kind" => ^kind, "title" => ^title, "slug" => ^slug, "path" => ^path} =
               targets[id]

      render_hook(view, "page_repository:resolve", %{"id" => id})

      assert_reply(view, %{
        ok: true,
        page: %{id: ^id, kind: ^kind, title: ^title, slug: ^slug, path: ^path}
      })
    end

    render_hook(view, "page_repository:ensure", %{"title" => "Winter Plans"})

    assert_reply(view, %{ok: true, page: %{kind: "wiki"}})
    assert Page.list!(scope: scope) |> Enum.any?(&(&1.name == "Winter Plans"))
  end

  test "topic tabs keep the selection until the selected list becomes empty", %{
    conn: conn,
    scope: scope
  } do
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: scope)
    page = Page.ensure!(scope, "Plans")
    item = Ash.create!(Lex.Items.Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    {:ok, view, _html} = live(conn, ~p"/test-space/topics/cycling")
    pages = "[data-testid='topic-pages']"
    items = "[data-testid='topic-items']"
    item_tab = "[data-testid='topic-tab-items']"

    refute has_element?(view, item_tab)
    assert {:ok, _} = Tagging.Relevancy.set(page, topic.id, 5, scope)
    assert has_element?(view, pages, "Plans")
    assert {:ok, rating} = Tagging.Relevancy.set(item, topic.id, 7, scope)
    view |> element(item_tab) |> render_click()
    refute has_element?(view, pages)
    assert has_element?(view, items, "Alice")

    Page.rename!(page, "Routes", scope: scope)
    assert has_element?(view, items, "Alice")
    assert {:ok, _} = Tagging.Relevancy.remove(item, rating, scope)
    refute has_element?(view, item_tab)
    assert has_element?(view, pages, "Routes")
  end

  test "topic pages follow ratings, renames and deletions", %{conn: conn, scope: scope} do
    cycling = Ash.create!(Topic, %{name: "Cycling"}, scope: scope)
    hiking = Ash.create!(Topic, %{name: "Hiking"}, scope: scope)
    page = Page.ensure!(scope, "Plans")
    {:ok, view, _html} = live(conn, ~p"/test-space/topics/cycling")
    pages = "[data-testid='topic-pages']"

    assert {:ok, rating} = Tagging.Relevancy.set(page, cycling.id, 5, scope)
    assert has_element?(view, pages, "Plans")
    assert {:ok, _} = Tagging.Relevancy.set(rating, hiking.id, 7, scope)
    refute has_element?(view, pages, "Plans")

    render_patch(view, ~p"/test-space/topics/hiking")
    assert has_element?(view, pages, "Plans")
    page = Page.rename!(page, "Routes", scope: scope)
    assert has_element?(view, pages, "Routes")
    assert :ok = Ash.destroy(page, scope: scope)
    refute has_element?(view, pages, "Routes")
  end

  test "tagged items follow topic changes, title edits and deletions", %{conn: conn, scope: scope} do
    cycling = Ash.create!(Topic, %{name: "Cycling"}, scope: scope)
    hiking = Ash.create!(Topic, %{name: "Hiking"}, scope: scope)
    item = Ash.create!(Lex.Items.Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    {:ok, view, _html} = live(conn, ~p"/test-space/topics/cycling")
    items = "[data-testid='topic-items']"

    assert {:ok, rating} = Tagging.Relevancy.set(item, cycling.id, 5, scope)
    assert has_element?(view, items, "Alice")
    assert {:ok, _} = Tagging.Relevancy.set(rating, hiking.id, 7, scope)
    refute has_element?(view, items, "Alice")

    render_patch(view, ~p"/test-space/topics/hiking")
    assert has_element?(view, items, "Alice")
    item = Ash.update!(item, %{title: "Alicia"}, scope: scope)
    assert has_element?(view, items, "Alicia")
    assert :ok = Ash.destroy(item, scope: scope)
    refute has_element?(view, items, "Alicia")
  end

  test "the topic overview shows live item and page counts", %{conn: conn, scope: scope} do
    topic = Ash.create!(Topic, %{name: "Hobbies"}, scope: scope)
    page = Page.ensure!(scope, "Plans")
    item = Ash.create!(Lex.Items.Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    {:ok, overview, _html} = live(conn, ~p"/test-space/topics")
    {:ok, detail, _html} = live(conn, ~p"/test-space/topics/hobbies")
    counter = "[data-testid='topic-items-count']"
    pages = "[data-testid='topic-pages-count']"

    refute has_element?(detail, pages)
    assert {:ok, _} = Tagging.Relevancy.set(page, topic.id, 5, scope)
    assert has_element?(overview, pages, "1")
    assert has_element?(overview, counter, "0")
    refute has_element?(detail, counter)
    assert {:ok, rating} = Tagging.Relevancy.set(item, topic.id, 5, scope)
    assert has_element?(overview, counter, "1")
    assert {:ok, _} = Tagging.Relevancy.remove(item, rating, scope)
    assert has_element?(overview, counter, "0")
    assert {:ok, _} = Tagging.Relevancy.set(item, topic.id, 5, scope)
    assert has_element?(overview, counter, "1")
    assert :ok = Ash.destroy(item, scope: scope)
    assert has_element?(overview, counter, "0")
    assert has_element?(overview, pages, "1")
    assert :ok = Ash.destroy(page, scope: scope)
    assert has_element?(overview, pages, "0")
  end

  test "only the topic overview graph shows the live tagged member count", %{
    conn: conn,
    scope: scope
  } do
    topic = Ash.create!(Topic, %{name: "Hobbies"}, scope: scope)
    {:ok, overview, _html} = live(conn, ~p"/test-space/topics")
    {:ok, detail, _html} = live(conn, ~p"/test-space/topics/hobbies")
    counter = "[data-testid='topic-member-count']"

    assert has_element?(overview, counter, "0")
    refute has_element?(detail, counter)

    assert {:ok, tagging} =
             Tagging.set(
               scope.membership,
               topic,
               scope.membership,
               %{dimensions: %{}, text: "Notes"},
               scope: scope
             )

    assert has_element?(overview, counter, "1")
    refute has_element?(detail, counter)

    assert {:ok, _} = Tagging.remove(tagging, scope: scope)
    assert has_element?(overview, counter, "0")
  end

  test "refreshes link targets after a topic rename or member deactivation", %{
    conn: conn,
    scope: scope
  } do
    scope |> Page.ensure!("Home")
    topic = Ash.create!(Topic, %{name: "Old Topic"}, action: :create, scope: scope)
    profile = scope |> add_member(create_user("Profile Account"), "Active Profile")
    other_scope = create_scope("Other Space", create_user("Other Owner"))
    other_page = other_scope |> Page.ensure!("Other Page")
    {:ok, %{id: topic_id}} = scope |> Page.description(topic)
    {:ok, %{id: member_id}} = scope |> Page.description(profile.membership)
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    assert %{"title" => "Old Topic"} = editor_link_targets(view)[topic_id]
    assert %{"title" => "Active Profile"} = editor_link_targets(view)[member_id]
    refute Map.has_key?(editor_link_targets(view), other_page.id)

    topic
    |> Ash.Changeset.for_update(:rename, %{name: "New Topic"}, scope: scope)
    |> Ash.update!()

    assert %{"title" => "New Topic", "path" => "/test-space/topics/new-topic"} =
             editor_link_targets(view)[topic_id]

    assert {:ok, _membership} = scope |> Membership.disable(profile.membership)
    refute Map.has_key?(editor_link_targets(view), member_id)

    for id <- [member_id, other_page.id] do
      render_hook(view, "page_repository:resolve", %{"id" => id})
      assert_reply(view, %{ok: false})
    end
  end

  test "the first and last backlink update the button and panel", %{conn: conn, scope: scope} do
    target = Page.ensure!(scope, "Target")
    source = Page.ensure!(scope, "Source")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/target")
    toggle = "[data-testid='backlinks-toggle']"
    assert has_element?(view, toggle <> "[disabled]")

    assert :ok = save_backlinks(scope, source, [target])
    refute has_element?(view, toggle <> "[disabled]")
    refute has_element?(view, "[data-testid='page-backlinks']")
    view |> element(toggle) |> render_click()
    assert has_element?(view, "[data-testid='page-backlinks']", "Source")

    assert :ok = save_backlinks(scope, source, [])
    assert has_element?(view, toggle <> "[disabled]")
    refute has_element?(view, "[data-testid='page-backlinks']")
  end

  test "backlinks and topic ratings share the same panel", %{conn: conn, scope: scope} do
    target = Page.ensure!(scope, "Target")
    source = Page.ensure!(scope, "Source")
    assert :ok = save_backlinks(scope, source, [target])
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/target")
    backlinks = element(view, "[data-testid='backlinks-toggle']")
    ratings = element(view, "[data-testid='relevancy-toggle']")

    render_click(ratings)
    assert has_element?(view, "[data-testid='relevancy-form']")
    render_click(backlinks)
    assert has_element?(view, "[data-testid='page-backlinks']")
    refute has_element?(view, "[data-testid='relevancy-form']")
    render_click(backlinks)
    refute has_element?(view, "[data-testid='page-backlinks']")
    refute has_element?(view, "[data-testid='relevancy-form']")

    render_click(backlinks)
    render_click(ratings)
    refute has_element?(view, "[data-testid='page-backlinks']")
    assert has_element?(view, "[data-testid='relevancy-form']")
  end

  test "updates open backlinks when sources change", %{conn: conn, scope: scope} do
    target = Page.ensure!(scope, "Target")
    source = Page.ensure!(scope, "Source")
    profile = add_member(scope, create_user("Profile Account"), "Active Profile")
    {:ok, member_page} = Page.description(scope, profile.membership)
    assert :ok = save_backlinks(scope, source, [target])
    assert :ok = save_backlinks(profile, member_page, [target])

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/target")
    view |> element("[data-testid='backlinks-toggle']") |> render_click()
    assert has_element?(view, "[data-testid='page-backlinks']", "Source")
    assert has_element?(view, "[data-testid='page-backlinks']", "Active Profile")

    source = Page.rename!(source, "Renamed Source", scope: scope)

    assert has_element?(
             view,
             "[data-testid='page-backlinks'] a[href='/test-space/wiki/renamed-source']",
             "Renamed Source"
           )

    assert {:ok, _membership} = Membership.disable(scope, profile.membership)
    refute has_element?(view, "[data-testid='page-backlinks']", "Active Profile")

    assert :ok = Ash.destroy(source, scope: scope)
    refute has_element?(view, "[data-testid='page-backlinks']")
  end

  test "opens a missing page when it is created by another viewer", %{conn: conn, scope: scope} do
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/new-page")

    assert has_element?(view, "[data-testid='missing-page']")
    refute has_element?(view, "[data-testid='relevancy-toggle']")

    page = scope |> Page.ensure!("New Page")

    assert has_element?(view, "[data-testid='page-editor'][data-document-id='#{page.id}']")
    refute has_element?(view, "[data-testid='missing-page']")
    assert has_element?(view, "[data-testid='relevancy-toggle']")
  end

  test "topic ratings follow the current wiki page", %{conn: conn, scope: scope} do
    page = Page.ensure!(scope, "Plans")
    topic = Ash.create!(Topic, %{name: "Cycling"}, scope: scope)
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/plans")

    assert {:ok, _} = Tagging.Relevancy.set(page, topic.id, 8, scope)
    view |> element("[data-testid='relevancy-toggle']") |> render_click()
    assert has_element?(view, "[data-testid='relevancy-rate']", topic.name)

    render_patch(view, ~p"/test-space/topics/cycling")
    refute has_element?(view, "[data-testid='relevancy-toggle']")
    refute has_element?(view, "[data-testid='relevancy-rate']")
  end

  test "revisiting a slug reuses its page id", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Summer Activities")
    {:ok, _view, first_html} = live(conn, ~p"/test-space/wiki/summer-activities")
    [page] = Page.list!(scope: scope)

    second_conn = conn |> recycle() |> log_in_user(scope.user)
    {:ok, _view, second_html} = live(second_conn, ~p"/test-space/wiki/summer-activities")

    assert first_html =~ ~s(data-document-id="#{page.id}")
    assert second_html =~ ~s(data-document-id="#{page.id}")
    assert length(Page.list!(scope: scope)) == 1
  end

  test "different slugs use different collaboration document ids", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    scope |> Page.ensure!("Summer Activities")
    {:ok, _view, home_html} = live(conn, ~p"/test-space/wiki/home")
    summer_conn = conn |> recycle() |> log_in_user(scope.user)
    {:ok, _view, summer_html} = live(summer_conn, ~p"/test-space/wiki/summer-activities")

    [home, summer] = Page.list!(scope: scope)

    assert home_html =~ ~s(data-document-id="#{home.id}")
    assert summer_html =~ ~s(data-document-id="#{summer.id}")
    refute home.id == summer.id
  end

  test "remains alive when a document is persisted", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Home")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    assert :ok = page |> PageDocument.persist_collaboration("main", document("updated"))

    assert has_element?(view, "[data-testid='page-editor'][data-document-id='#{page.id}']")
  end

  test "pushes updated content for embedded pages in the same space", %{
    conn: conn,
    scope: scope
  } do
    scope |> Page.ensure!("Home")
    embedded_page = scope |> Page.ensure!("Reusable Page")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")
    snapshot = document_snapshot("main", "Reusable content")

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(
               embedded_page,
               "main",
               document("Reusable content"),
               %{
                 lexical_state: snapshot["lexical_state"],
                 search_text: snapshot["search_text"]
               }
             )

    page_id = embedded_page.id
    lexical_state = snapshot["lexical_state"]

    assert_push_event(view, "page_content_updated", %{
      content_hash: content_hash,
      lexical_state: ^lexical_state,
      page_id: ^page_id
    })

    assert is_binary(content_hash)
  end

  test "does not expose content updates from another space", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    other_scope = create_scope("Other Space", scope.user)
    other_page = other_scope |> Page.ensure!("Private Page")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")
    snapshot = document_snapshot("main", "Private content")

    assert :ok =
             other_scope
             |> Lex.DataCase.save_page_document(
               other_page,
               "main",
               document("Private content"),
               %{
                 lexical_state: snapshot["lexical_state"],
                 search_text: snapshot["search_text"]
               }
             )

    refute_push_event(view, "page_content_updated", %{})
  end

  test "saves inline embeds as revisions of the referenced page", %{
    conn: conn,
    scope: scope
  } do
    containing_page = scope |> Page.ensure!("Home")
    embedded_page = scope |> Page.ensure!("Reusable Page")
    {:ok, shared_doc} = scope |> Collaboration.open_document("#{embedded_page.id}/main")
    :ok = SharedDoc.observe(shared_doc)
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    render_hook(view, "page_repository:save", %{
      "documents" => [document_snapshot("main", "Embedded content")],
      "page_id" => embedded_page.id
    })

    assert [%{search_text: "Embedded content"}] =
             scope |> PageRevision.list!(embedded_page)

    assert [] = scope |> PageRevision.list!(containing_page)

    monitor = Process.monitor(shared_doc)
    :ok = Collaboration.close_document(shared_doc)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
  end

  test "Done saves the editor and returns to the page", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")
    [page] = Page.list!(scope: scope)
    {:ok, shared_doc} = scope |> Collaboration.open_document("#{page.id}/main")
    :ok = SharedDoc.observe(shared_doc)

    assert has_element?(view, "[data-testid='page-editor'][data-editable=false]")
    assert has_element?(view, "button[aria-label='Edit']")

    enable_editing(view)

    assert has_element?(view, "[data-testid='page-editor'][data-editable=true]")
    assert has_element?(view, "[data-testid='page-done']")
    refute has_element?(view, "[data-testid='revisions-toggle']")

    view
    |> element("[data-testid='page-done']")
    |> render_click()

    assert_push_event(view, "page_save_requested", %{request_id: request_id})
    assert has_element?(view, "[data-testid='page-editor'][data-editable=false]")
    view |> element("[data-testid='page-done']") |> render_click()
    refute_push_event(view, "page_save_requested", %{})

    render_hook(view, "editing:save", %{
      "request_id" => request_id,
      "documents" => [document_snapshot("main", "Home content")]
    })

    refute_patched(view)

    render_click(view, "editing:done")
    refute_patched(view)
    assert has_element?(view, "[data-testid='page-editor'][data-editable=false]")
    assert has_element?(view, "button[aria-label='Edit']")
    assert [page_document] = Ash.read!(PageDocument, scope: scope)
    assert page_document.search_text == "Home content"
    assert [revision] = Ash.read!(PageRevision, scope: scope)
    assert revision.lexical_state == document_snapshot("main", "Home content")["lexical_state"]
    assert revision.search_text == "Home content"

    monitor = Process.monitor(shared_doc)
    :ok = Collaboration.close_document(shared_doc)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
  end

  test "restores edit mode when saving fails", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    enable_editing(view)

    view
    |> element("[data-testid='page-done']")
    |> render_click()

    assert_push_event(view, "page_save_requested", %{request_id: request_id})

    render_hook(view, "editing:save", %{"request_id" => request_id, "error" => "snapshot_failed"})

    assert has_element?(view, "[data-testid='page-editor'][data-editable=true]")
    assert has_element?(view, "[data-testid='page-done']")
    assert render(view) =~ "Could not save the document"
    refute_patched(view)
  end

  test "ignores old save replies after navigating to another editing session", %{
    conn: conn,
    scope: scope
  } do
    original = Page.ensure!(scope, "Original Page")
    destination = Page.ensure!(scope, "Destination Page")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/original-page")

    enable_editing(view)
    view |> element("[data-testid='page-done']") |> render_click()
    assert_push_event(view, "page_save_requested", %{request_id: original_id})

    destination_path = ~p"/test-space/wiki/destination-page"
    render_patch(view, destination_path)
    assert_patch(view, destination_path)

    enable_editing(view)
    view |> element("[data-testid='page-done']") |> render_click()
    assert_push_event(view, "page_save_requested", %{request_id: destination_id})
    refute original_id == destination_id

    render_hook(view, "editing:save", %{
      "request_id" => original_id,
      "documents" => [document_snapshot("main", "Old content")]
    })

    assert_reply(view, %{ok: false})
    render_hook(view, "editing:save", %{"request_id" => original_id, "error" => "late"})
    assert_reply(view, %{ok: false})
    refute render(view) =~ "Could not save the document"
    assert has_element?(view, "[data-testid='page-editor'][data-editable=false]")
    assert [] = PageRevision.list!(scope, original)
    assert [] = PageRevision.list!(scope, destination)

    render_hook(view, "editing:save", %{
      "request_id" => destination_id,
      "error" => "snapshot_failed"
    })

    assert_reply(view, %{ok: false})
    assert has_element?(view, "[data-testid='page-editor'][data-editable=true]")
  end

  test "topic info links to the author’s space identity", %{conn: conn, scope: scope} do
    author = create_user("Private Account Name")
    {:ok, invitation} = Membership.invite(scope, author.id)
    author_scope = %{scope | user: author, membership: invitation}
    {:ok, membership} = Membership.accept(author_scope, invitation, "Space Author")
    author_scope = %{author_scope | membership: membership}
    Ash.create!(Topic, %{name: "Shared Topic"}, action: :create, scope: author_scope)

    {:ok, view, _html} = live(conn, ~p"/test-space/topics/shared-topic")
    view |> element("[data-testid='page-info-toggle']") |> render_click()

    assert has_element?(
             view,
             "[data-testid='topic-author'] a[href='/test-space/members/space-author']",
             "Space Author"
           )

    refute has_element?(view, "[data-testid='topic-author']", "Private Account Name")
  end

  test "renames a page from the actions dropdown", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/summer-activities")

    open_rename(view)

    assert has_element?(
             view,
             "[data-testid='rename-form'] input[value='Summer Activities']"
           )

    view
    |> form("[data-testid='rename-form']", rename: %{name: "Winter Activities"})
    |> render_submit()

    assert_patch(view, ~p"/test-space/wiki/winter-activities")
    assert Page.get!(page.id, scope: scope).name == "Winter Activities"
    assert Page.get!(page.id, scope: scope).slug == "winter-activities"

    refute has_element?(view, "[data-testid='rename-form']")
    assert has_element?(view, "h2", "Winter Activities")
  end

  test "returns viewers to the wiki index when the open page is deleted", %{
    conn: conn,
    scope: scope
  } do
    Page.ensure!(scope, "Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/summer-activities")
    second_conn = conn |> recycle() |> log_in_user(scope.user)
    {:ok, other, _html} = live(second_conn, ~p"/test-space/wiki/summer-activities")

    view |> element("[data-testid='page-delete']") |> render_click()
    assert_redirect(view, ~p"/test-space/wiki")
    assert_redirect(other, ~p"/test-space/wiki")
  end

  test "propagates a rename to other viewers of the same page", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Summer Activities")
    {:ok, first_view, _html} = live(conn, ~p"/test-space/wiki/summer-activities")
    second_conn = conn |> recycle() |> log_in_user(scope.user)
    {:ok, second_view, _html} = live(second_conn, ~p"/test-space/wiki/summer-activities")

    open_rename(first_view)

    first_view
    |> form("[data-testid='rename-form']", rename: %{name: "Winter Activities"})
    |> render_submit()

    assert_patch(second_view, ~p"/test-space/wiki/winter-activities")
    assert has_element?(second_view, "h2", "Winter Activities")
  end

  test "saves to the renamed page when another tab renames it during editing", %{
    conn: conn,
    scope: scope
  } do
    page = scope |> Page.ensure!("Summer Activities")
    {:ok, editor, _html} = live(conn, ~p"/test-space/wiki/summer-activities")
    second_conn = conn |> recycle() |> log_in_user(scope.user)
    {:ok, renamer, _html} = live(second_conn, ~p"/test-space/wiki/summer-activities")
    {:ok, shared_doc} = scope |> Collaboration.open_document("#{page.id}/main")
    :ok = SharedDoc.observe(shared_doc)

    enable_editing(editor)

    renamer
    |> open_rename()
    |> form("[data-testid='rename-form']", rename: %{name: "Winter Activities"})
    |> render_submit()

    assert has_element?(editor, "h2", "Winter Activities")
    assert has_element?(editor, "[data-testid='page-editor'][data-editable=true]")
    refute_patched(editor)

    editor |> element("[data-testid='page-done']") |> render_click()
    assert_push_event(editor, "page_save_requested", %{request_id: request_id})

    render_hook(editor, "editing:save", %{
      "request_id" => request_id,
      "documents" => [document_snapshot("main", "Updated activities")]
    })

    assert_patch(editor, ~p"/test-space/wiki/winter-activities")
    assert [%PageRevision{search_text: "Updated activities"}] = scope |> PageRevision.list!(page)

    monitor = Process.monitor(shared_doc)
    :ok = Collaboration.close_document(shared_doc)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
  end

  test "refreshes page references when another page is renamed", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    summer = scope |> Page.ensure!("Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    Page.rename!(summer, "Winter Activities", scope: scope)

    assert has_element?(view, "[data-testid='page-editor'][data-pages*='Winter Activities']")
    refute has_element?(view, "[data-testid='page-editor'][data-pages*='Summer Activities']")
  end

  test "refreshes page references when another page is created", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")

    scope |> Page.ensure!("Summer Activities")

    assert has_element?(view, "[data-testid='page-editor'][data-pages*='Summer Activities']")
  end

  test "Done closes the rename panel and discards the draft", %{conn: conn, scope: scope} do
    page = Page.ensure!(scope, "Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/summer-activities")

    view
    |> open_rename()
    |> form("[data-testid='rename-form']", rename: %{name: "Unsaved Title"})
    |> render_change()

    view |> element("[data-testid='page-done']") |> render_click()

    refute has_element?(view, "[data-testid='rename-form']")
    assert has_element?(view, "[data-testid='rename-start']")
    assert Page.get!(page.id, scope: scope).name == "Summer Activities"
  end

  test "cancels an unsaved page title", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/summer-activities")

    open_rename(view)

    view
    |> form("[data-testid='rename-form']", rename: %{name: "Unsaved Title"})
    |> render_change()

    view
    |> element("[data-testid='rename-cancel']")
    |> render_click()

    refute has_element?(view, "[data-testid='rename-form']")
    assert has_element?(view, "[data-testid='rename-start']")
    assert Page.get!(page.id, scope: scope).name == "Summer Activities"
  end

  test "cancels an unsaved page title with Escape", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/summer-activities")

    open_rename(view)

    view
    |> form("[data-testid='rename-form']", rename: %{name: "Unsaved Title"})
    |> render_change()

    view
    |> element("[data-testid='rename-form']")
    |> render_keydown(%{"key" => "Escape"})

    refute has_element?(view, "[data-testid='rename-form']")
    assert has_element?(view, "[data-testid='rename-start']")
    assert Page.get!(page.id, scope: scope).name == "Summer Activities"
  end

  test "shows title errors without renaming the page", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Winter Activities")
    page = scope |> Page.ensure!("Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/summer-activities")

    open_rename(view)

    view
    |> form("[data-testid='rename-form']", rename: %{name: "Winter Activities"})
    |> render_submit()

    assert render(view) =~ "Not available"
    assert Page.get!(page.id, scope: scope).name == "Summer Activities"
  end

  test "the version count follows saves and page navigation", %{conn: conn, scope: scope} do
    home = Page.ensure!(scope, "Home")
    Page.ensure!(scope, "Plans")
    create_revision(scope, home, "First version")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")
    count = "[data-testid='page-versions-count']"

    assert has_element?(view, count, "1")
    create_revision(scope, home, "Second version")
    assert has_element?(view, count, "2")
    render_patch(view, ~p"/test-space/wiki/plans")
    assert has_element?(view, count, "0")
  end

  test "browses revisions with URL-backed previous and next navigation", %{
    conn: conn,
    scope: scope
  } do
    page = scope |> Page.ensure!("Home")
    first_revision = scope |> create_revision(page, "First version")
    second_revision = scope |> create_revision(page, "Second version")

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home")
    view |> element("[data-testid='revisions-toggle']") |> render_click()
    assert_patch(view, ~p"/test-space/wiki/home/versions")

    assert has_element?(view, "#revision-preview-#{second_revision.id}")
    assert render(view) =~ "First version"
    assert has_element?(view, "[data-testid='page-done']")
    assert has_element?(view, "a#previous-revision")
    assert has_element?(view, "button#next-revision[disabled]")

    view
    |> element("a#previous-revision")
    |> render_click()

    assert_patch(view, ~p"/test-space/wiki/home/versions/1")
    assert has_element?(view, "#revision-preview-#{first_revision.id}")

    assert has_element?(
             view,
             "#revision-preview-#{first_revision.id}[data-previous-lexical-state='null']"
           )

    assert has_element?(view, "button#previous-revision[disabled]")
    assert has_element?(view, "a#next-revision")
    assert has_element?(view, "[data-testid='page-editor'][data-editable=false]")

    view |> element("[data-testid='page-done']") |> render_click()

    assert_patch(view, ~p"/test-space/wiki/home")

    render_click(view, "revisions:done")
    refute_patched(view)
    refute has_element?(view, "[phx-hook='LexicalRevisionPreview']")
  end

  test "shows an empty history before the first version", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home/versions")

    assert render(view) =~ "No versions yet"
    refute has_element?(view, "button[aria-label='Restore revision']")
  end

  test "passes the authenticated user to revision previews", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Home")
    revision = scope |> create_revision(page, "First version")

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home/versions")

    assert has_element?(
             view,
             "#revision-preview-#{revision.id}[data-collaborator-display-name][data-collaborator-hue]"
           )
  end

  test "shows who contributed to a revision", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Home")
    contributor = create_user("Private Account Name")
    contributor_scope = scope |> add_member(contributor, "Revision Contributor")
    _revision = scope |> create_revision(page, "First version", [contributor_scope.membership.id])

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home/versions")

    assert has_element?(
             view,
             "[data-testid='revision-contributors']",
             "Revision Contributor"
           )

    refute render(view) =~ "Private Account Name"
    assert {:ok, _former} = Membership.disable(scope, contributor_scope.membership)

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home/versions")

    assert has_element?(
             view,
             ~s([data-testid="revision-contributors"] a[href="/test-space/members/former/1"])
           )

    refute render(view) =~ "Revision Contributor"
  end

  test "does not open an out-of-range revision number", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    other_page = scope |> Page.ensure!("Other Page")
    _revision = scope |> create_revision(other_page, "Other content")

    assert_raise Ash.Error.Query.NotFound, fn ->
      live(conn, ~p"/test-space/wiki/home/versions/1")
    end
  end

  test "preserves the current document before restoring a revision", %{
    conn: conn,
    scope: scope
  } do
    page = scope |> Page.ensure!("Home")
    source_revision = scope |> create_revision(page, "First version")
    _current_revision = scope |> create_revision(page, "Current version")
    {:ok, shared_doc} = scope |> Collaboration.open_document("#{page.id}/main")
    :ok = SharedDoc.observe(shared_doc)

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/home/versions/1")

    view
    |> element("button[aria-label='Restore revision']")
    |> render_click()

    lexical_state = source_revision.lexical_state
    revision_id = source_revision.id

    assert_push_event(view, "revision_restore_started", %{
      lexical_state: ^lexical_state,
      revision_id: ^revision_id
    })

    render_hook(view, "revisions:preserve", %{
      "documents" => [document_snapshot("main", "Unsaved collaborative edits")]
    })

    [preserved_revision | _revisions] = scope |> PageRevision.list!(page)
    assert preserved_revision.restored_from_revision_id == nil
    assert preserved_revision.search_text == "Unsaved collaborative edits"

    render_hook(view, "revisions:save_restored", %{
      "documents" => [document_snapshot("main", "First version restored")],
      "revision_id" => source_revision.id
    })

    assert_patch(view, ~p"/test-space/wiki/home")

    [restored_revision, preserved_revision_after_restore | _revisions] =
      scope |> PageRevision.list!(page)

    assert restored_revision.restored_from_revision_id == source_revision.id
    assert restored_revision.search_text == "First version restored"
    assert preserved_revision_after_restore.id == preserved_revision.id

    monitor = Process.monitor(shared_doc)
    :ok = Collaboration.close_document(shared_doc)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
  end

  test "invalid slugs return not found and do not create pages", %{conn: conn, scope: scope} do
    error =
      assert_raise Ash.Error.Query.NotFound, fn ->
        get(conn, "/test-space/wiki/---")
      end

    assert Plug.Exception.status(error) == 404
    assert Page.list!(scope: scope) == []
  end

  defp save_backlinks(scope, source, targets) do
    links = Enum.map(targets, &%{"type" => "wiki-link", "pageId" => &1.id})
    state = %{"root" => %{"children" => links}}

    Lex.DataCase.save_page_revision(scope, source, %{lexical_state: state, search_text: ""}, nil)
  end

  defp document(text) do
    doc = Yex.Doc.new()
    doc |> Yex.Doc.get_text("content") |> Yex.Text.insert(0, text)
    doc
  end

  defp add_member(scope, user, display_name) do
    {:ok, membership} = scope |> Membership.invite(user.id)
    member_scope = %{scope | membership: membership, user: user}
    {:ok, membership} = member_scope |> Membership.accept(membership, display_name)

    %{member_scope | membership: membership}
  end

  defp editor_link_targets(view) do
    [{_tag, attrs, _children}] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("[data-testid='page-editor']")
      |> LazyHTML.to_tree()

    {"data-pages", encoded} = List.keyfind(attrs, "data-pages", 0)
    encoded |> Jason.decode!() |> Map.new(&{&1["id"], &1})
  end

  defp enable_editing(view) do
    view
    |> element("[data-testid='editing-toggle']")
    |> render_click()

    refute_patched(view)
  end

  defp open_rename(view) do
    view
    |> element("[data-testid='rename-start']")
    |> render_click()

    view
  end

  defp document_snapshot(document_key, text) do
    %{
      "document_key" => document_key,
      "lexical_state" => %{
        "root" => %{
          "children" => [],
          "text" => text,
          "type" => "root",
          "version" => 1
        }
      },
      "search_text" => text
    }
  end

  defp create_revision(scope, page, text, contributor_membership_ids \\ []) do
    assert :ok =
             scope
             |> Lex.DataCase.save_page_revision(
               page,
               %{
                 contributor_membership_ids: contributor_membership_ids,
                 lexical_state: document_snapshot("main", text)["lexical_state"],
                 search_text: text
               },
               nil
             )

    scope |> PageRevision.list!(page) |> List.first()
  end
end
