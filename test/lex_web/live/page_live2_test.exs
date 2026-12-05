defmodule LexWeb.PageLive2Test do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Topics.Topic

  setup :authenticate

  test "adds a self-assessment and refreshes the other tab", %{conn: conn, current_user: user} do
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
