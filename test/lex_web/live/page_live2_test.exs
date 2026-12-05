defmodule LexWeb.PageLive2Test do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic

  setup :authenticate

  test "adds, edits, and removes a self-assessment across tabs", %{conn: conn, current_user: user} do
    scope = create_scope("Test Space", user)

    topic =
      Topic
      |> Ash.Changeset.for_create(:create, %{name: "Gardening"}, scope: scope)
      |> Ash.create!()

    path = ~p"/test-space/2/members/#{scope.membership.slug}"
    {:ok, first, _html} = live(conn, path)
    second_conn = conn |> recycle() |> log_in_user(user)
    {:ok, second, _html} = live(second_conn, path)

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

    first |> element("[data-testid='assessment-edit']") |> render_click()
    assert has_element?(first, "#{selector} [role='combobox']", "Gardening")
    assert has_element?(first, "#{selector} textarea", "Growing herbs")

    assessment = %{assessment | text: "Growing herbs and tomatoes"}
    first |> form(selector, tagging: assessment) |> render_submit()
    assert render(first) =~ "Growing herbs and tomatoes"
    assert render(second) =~ "Growing herbs and tomatoes"

    first |> element("[data-testid='assessment-edit']") |> render_click()
    first |> element("[data-testid='assessment-remove']") |> render_click()
    refute has_element?(first, "a", "Gardening")
    refute has_element?(second, "a", "Gardening")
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

    path = ~p"/test-space/2/members/#{scope.membership.slug}"
    {:ok, profile, _html} = live(conn, path)
    author_conn = conn |> recycle() |> log_in_user(author)
    {:ok, visitor, _html} = live(author_conn, path)

    visitor |> element("[data-testid='endorsement-start']") |> render_click()
    selector = "[data-testid='profile-tagging-form']"
    refute has_element?(visitor, "#{selector} input[type='range']")

    endorsement = %{topic_id: topic.id, text: "A thoughtful mentor"}
    visitor |> form(selector, tagging: endorsement) |> render_change()
    visitor |> form(selector, tagging: endorsement) |> render_submit()

    refute has_element?(visitor, selector)
    assert has_element?(profile, "a", "Gardening")
    assert render(profile) =~ "A thoughtful mentor"

    refute has_element?(profile, "[data-testid='endorsement-edit']")
    refute has_element?(visitor, "[data-testid='endorsement-remove']")

    visitor |> element("[data-testid='endorsement-edit']") |> render_click()
    assert has_element?(visitor, "#{selector} [role='combobox']", "Gardening")
    assert has_element?(visitor, "#{selector} textarea", "A thoughtful mentor")

    endorsement = %{endorsement | text: "A thoughtful mentor who makes gardening fun"}
    visitor |> form(selector, tagging: endorsement) |> render_submit()
    assert render(profile) =~ endorsement.text
    assert render(visitor) =~ endorsement.text

    profile |> element("[data-testid='endorsement-remove']") |> render_click()
    refute has_element?(profile, "a", "Gardening")
    refute has_element?(visitor, "a", "Gardening")
  end

  test "renaming a topic redirects both tabs and preserves the versions view", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)

    Topic
    |> Ash.Changeset.for_create(:create, %{name: "Summer Plans"}, scope: scope)
    |> Ash.create!()

    {:ok, first, _html} = live(conn, ~p"/test-space/2/topics/summer-plans")
    second_conn = conn |> recycle() |> log_in_user(user)
    {:ok, second, _html} = live(second_conn, ~p"/test-space/2/topics/summer-plans/versions")

    render_click(first, "info:open")
    first |> element("[data-testid='rename-start']") |> render_click()

    first
    |> form("[data-testid='rename-form']", rename: %{name: "Winter Plans"})
    |> render_submit()

    assert_patch(first, ~p"/test-space/2/topics/winter-plans")
    assert_patch(second, ~p"/test-space/2/topics/winter-plans/versions")
    assert has_element?(second, "h2", "Winter Plans")
  end
end
