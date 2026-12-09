defmodule LexWeb.PageLiveFlowsTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Collaboration
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageRevision
  alias Yex.Sync.SharedDoc

  setup :authenticate

  test "saves an inline wiki embed to its own page and syncs it to a viewer", %{
    conn: conn,
    current_user: owner
  } do
    scope = create_scope("Test Space", owner)
    containing_page = Page.ensure!(scope, "Home")
    embedded_page = Page.ensure!(scope, "Reusable Page")
    page_id = embedded_page.id
    viewer = create_user("Embed Viewer")
    {:ok, membership} = Membership.invite(scope, viewer.id)
    viewer_scope = %{scope | user: viewer, membership: membership}
    {:ok, _membership} = Membership.accept(viewer_scope, membership, viewer.display_name)

    path = ~p"/test-space/wiki/home"
    {:ok, editor, _html} = live(conn, path)
    viewer_conn = conn |> recycle() |> log_in_user(viewer)
    {:ok, reader, _html} = live(viewer_conn, path)

    assert has_element?(
             editor,
             ~s([data-testid="page-editor"][data-save-page-event="page_repository:save"])
           )

    assert has_element?(reader, ~s([data-testid="page-editor"][data-editable="false"]))

    {:ok, shared_doc} = Collaboration.open_document(scope, "#{page_id}/main")
    :ok = SharedDoc.observe(shared_doc)

    lexical_state = %{
      "root" => %{
        "children" => [],
        "text" => "Embedded content",
        "type" => "root",
        "version" => 1
      }
    }

    snapshot = %{
      "document_key" => "main",
      "lexical_state" => lexical_state,
      "search_text" => "Embedded content"
    }

    save_params = %{"documents" => [snapshot], "page_id" => page_id}
    render_hook(editor, "page_repository:save", save_params)
    assert_reply(editor, %{ok: true})

    assert [%{search_text: "Embedded content"}] = PageRevision.list!(scope, embedded_page)
    assert [] = PageRevision.list!(scope, containing_page)

    assert_push_event(reader, "page_content_updated", %{
      page_id: ^page_id,
      lexical_state: ^lexical_state
    })

    render_hook(reader, "page_repository:load_content", %{"id" => page_id})
    assert_reply(reader, %{ok: true, content: %{lexical_state: ^lexical_state}})

    denied_snapshot = %{
      snapshot
      | "lexical_state" => put_in(lexical_state, ["root", "text"], "Unauthorized edit"),
        "search_text" => "Unauthorized edit"
    }

    render_hook(reader, "page_repository:save", %{save_params | "documents" => [denied_snapshot]})
    assert_reply(reader, %{ok: false})
    assert [%{search_text: "Embedded content"}] = PageRevision.list!(scope, embedded_page)

    monitor = Process.monitor(shared_doc)
    :ok = Collaboration.close_document(shared_doc)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
  end

  test "creates a missing wiki page only after submitting a valid title", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/new-page")
    selector = "[data-testid='page-creation-form']"

    assert has_element?(view, selector)
    assert has_element?(view, "[data-testid='page-slug-preview']", "/wiki/new-page")
    assert {:ok, nil} = Page.fetch_by_slug(scope, "new-page")

    view |> form(selector, page: %{name: ""}) |> render_submit()
    assert has_element?(view, selector)
    refute has_element?(view, "[data-testid='page-slug-preview']")
    assert {:ok, nil} = Page.fetch_by_slug(scope, "new-page")

    view |> form(selector, page: %{name: "Better Title"}) |> render_change()
    assert has_element?(view, "[data-testid='page-slug-preview']", "/wiki/better-title")
    assert {:ok, nil} = Page.fetch_by_slug(scope, "better-title")

    view |> form(selector, page: %{name: "Better Title"}) |> render_submit()
    assert_redirect(view, ~p"/test-space/wiki/better-title")
    assert {:ok, %Page{name: "Better Title"}} = Page.fetch_by_slug(scope, "better-title")
  end

  test "a wiki viewer without edit privileges cannot create a missing page", %{
    conn: conn,
    current_user: owner
  } do
    scope = create_scope("Test Space", owner)
    user = create_user("Wiki Viewer")
    {:ok, membership} = Membership.invite(scope, user.id)
    viewer_scope = %{scope | user: user, membership: membership}
    {:ok, _membership} = Membership.accept(viewer_scope, membership, user.display_name)

    conn = conn |> recycle() |> log_in_user(user)
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki/new-page")

    assert has_element?(view, "[data-testid='missing-page']", "don’t have permission")
    refute has_element?(view, "[data-testid='page-creation-form']")

    render_hook(view, "variant:creation:create", %{"page" => %{"name" => "New page"}})
    assert {:ok, nil} = Page.fetch_by_slug(scope, "new-page")
  end

  test "sorts member taggings on a topic and persists valid choices", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)

    topic =
      Topic
      |> Ash.Changeset.for_create(:create, %{name: "Gardening"}, scope: scope)
      |> Ash.create!()

    Topic
    |> Ash.Changeset.for_create(:create, %{name: "Composting"}, scope: scope)
    |> Ash.create!()

    names = ["Alba", "Berta", "Clara"]

    for {name, interest} <- Enum.zip(names, [2, 8, 5]) do
      member = create_user(name)
      {:ok, membership} = Membership.invite(scope, member.id)
      member_scope = %{scope | user: member, membership: membership}
      {:ok, membership} = Membership.accept(member_scope, membership, name)
      member_scope = %{member_scope | membership: membership}

      assert {:ok, _tagging} =
               Tagging.set(
                 membership,
                 topic,
                 membership,
                 %{dimensions: %{"interest" => interest}, text: "Assessment by #{name}"},
                 scope: member_scope
               )
    end

    {:ok, view, html} = live(conn, ~p"/test-space/topics/gardening")
    assert html =~ ~s(phx-click="variant:taggings:sort")

    assert_order = fn html, names ->
      positions =
        Enum.map(names, fn name ->
          {position, _length} = :binary.match(html, "Assessment by #{name}")
          position
        end)

      assert positions == Enum.sort(positions)
    end

    assert_order.(html, ["Berta", "Clara", "Alba"])

    user_id = user.id

    for {direction, expected} <- [{"asc", names}, {"desc", Enum.reverse(names)}] do
      html = render_click(view, "variant:taggings:sort", %{"by" => "alpha"})
      assert_order.(html, expected)

      assert_push_event(view, "local-settings-changed", %{
        users: %{^user_id => %{topic_taggings: %{sorting: %{by: "alpha", direction: ^direction}}}}
      })
    end

    html = render_click(view, "variant:taggings:sort", %{"by" => "invalid"})
    assert_order.(html, Enum.reverse(names))
    refute_push_event(view, "local-settings-changed", %{})

    render_patch(view, ~p"/test-space/topics/composting")
    html = render_patch(view, ~p"/test-space/topics/gardening")
    assert_order.(html, Enum.reverse(names))
  end

  test "adds, edits, and removes a self-assessment across tabs", %{conn: conn, current_user: user} do
    scope = create_scope("Test Space", user)

    topic =
      Topic
      |> Ash.Changeset.for_create(:create, %{name: "Gardening"}, scope: scope)
      |> Ash.create!()

    path = ~p"/test-space/members/#{scope.membership.slug}"
    {:ok, first, _html} = live(conn, path)
    second_conn = conn |> recycle() |> log_in_user(user)
    {:ok, second, _html} = live(second_conn, path)
    topic_conn = conn |> recycle() |> log_in_user(user)
    {:ok, topic_view, _html} = live(topic_conn, ~p"/test-space/topics/gardening")

    first |> element("[data-testid='assessment-start']") |> render_click()
    first |> element("[data-testid='assessment-cancel']") |> render_click()
    refute has_element?(first, "[data-testid='profile-tagging-form']")

    first |> element("[data-testid='assessment-start']") |> render_click()

    assessment = %{topic_id: topic.id, interest: "8", experience: "3", text: "Growing herbs"}
    selector = "[data-testid='profile-tagging-form']"
    first |> form(selector, tagging: assessment) |> render_change()
    first |> form(selector, tagging: assessment) |> render_submit()

    refute has_element?(first, "[data-testid='profile-tagging-form']")
    assert has_element?(first, "a", "Gardening")
    assert has_element?(second, "a", "Gardening")
    assert render(second) =~ "Growing herbs"
    assert render(topic_view) =~ assessment.text

    first |> element("[data-testid='assessment-edit']") |> render_click()
    assert has_element?(first, "#{selector} [role='combobox']", "Gardening")

    user_id = user.id
    render_click(first, "variant:taggings:sort", %{"by" => "alpha"})

    assert_push_event(first, "local-settings-changed", %{
      users: %{^user_id => %{member_taggings: %{sorting: %{by: "alpha", direction: "asc"}}}}
    })

    assert has_element?(first, "#{selector} textarea", "Growing herbs")

    assessment = %{assessment | text: "Growing herbs and tomatoes"}
    first |> form(selector, tagging: assessment) |> render_submit()
    assert render(first) =~ "Growing herbs and tomatoes"
    assert render(second) =~ "Growing herbs and tomatoes"
    assert render(topic_view) =~ assessment.text

    first |> element("[data-testid='assessment-edit']") |> render_click()
    first |> element("[data-testid='assessment-remove']") |> render_click()
    refute has_element?(first, "a", "Gardening")
    refute has_element?(second, "a", "Gardening")
    refute render(topic_view) =~ assessment.text
  end

  test "edits an endorsement as its author and removes it as the recipient across tabs", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    author = create_user("Sandra")
    {:ok, membership} = scope |> Membership.invite(author.id)
    author_scope = %{scope | user: author, membership: membership}
    {:ok, _membership} = author_scope |> Membership.accept(membership, author.display_name)

    topic =
      Topic
      |> Ash.Changeset.for_create(:create, %{name: "Gardening"}, scope: scope)
      |> Ash.create!()

    path = ~p"/test-space/members/#{scope.membership.slug}"
    {:ok, profile, _html} = live(conn, path)
    author_conn = conn |> recycle() |> log_in_user(author)
    {:ok, visitor, _html} = live(author_conn, path)
    topic_conn = conn |> recycle() |> log_in_user(user)
    {:ok, topic_view, _html} = live(topic_conn, ~p"/test-space/topics/gardening")

    visitor |> element("[data-testid='endorsement-start']") |> render_click()
    selector = "[data-testid='profile-tagging-form']"
    refute has_element?(visitor, "#{selector} input[type='range']")

    endorsement = %{topic_id: topic.id, text: "A thoughtful mentor"}
    visitor |> form(selector, tagging: endorsement) |> render_change()
    visitor |> form(selector, tagging: endorsement) |> render_submit()

    refute has_element?(visitor, selector)
    assert has_element?(profile, "a", "Gardening")
    assert render(profile) =~ "A thoughtful mentor"
    assert render(topic_view) =~ endorsement.text

    refute has_element?(profile, "[data-testid='endorsement-edit']")
    refute has_element?(visitor, "[data-testid='endorsement-remove']")

    visitor |> element("[data-testid='endorsement-edit']") |> render_click()
    assert has_element?(visitor, "#{selector} [role='combobox']", "Gardening")
    assert has_element?(visitor, "#{selector} textarea", "A thoughtful mentor")

    endorsement = %{endorsement | text: "A thoughtful mentor who makes gardening fun"}
    visitor |> form(selector, tagging: endorsement) |> render_submit()
    assert render(profile) =~ endorsement.text
    assert render(visitor) =~ endorsement.text
    assert render(topic_view) =~ endorsement.text

    profile |> element("[data-testid='endorsement-remove']") |> render_click()
    refute has_element?(profile, "a", "Gardening")
    refute has_element?(visitor, "a", "Gardening")
    refute render(topic_view) =~ endorsement.text
  end

  test "renaming a topic redirects both tabs and preserves the versions view", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)

    Topic
    |> Ash.Changeset.for_create(:create, %{name: "Summer Plans"}, scope: scope)
    |> Ash.create!()

    {:ok, first, _html} = live(conn, ~p"/test-space/topics/summer-plans")
    second_conn = conn |> recycle() |> log_in_user(user)
    {:ok, second, _html} = live(second_conn, ~p"/test-space/topics/summer-plans/versions")

    render_click(first, "info:open")
    first |> element("[data-testid='rename-start']") |> render_click()

    first
    |> form("[data-testid='rename-form']", rename: %{name: "Winter Plans"})
    |> render_submit()

    assert_patch(first, ~p"/test-space/topics/winter-plans")
    assert_patch(second, ~p"/test-space/topics/winter-plans/versions")
    assert has_element?(second, "h2", "Winter Plans")
  end
end
