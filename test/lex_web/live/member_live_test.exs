defmodule LexWeb.MemberLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "active members can view another active member's profile", %{conn: conn, scope: scope} do
    viewer = create_user("Profile Viewer")
    viewer_scope = scope |> add_member(viewer, "Profile Viewer")
    profile = create_user("Profile Member")
    profile_scope = scope |> add_member(profile, "Profile Member")
    conn = conn |> recycle() |> log_in_user(viewer)

    {:ok, view, _html} =
      live(conn, ~p"/test-space/members/#{profile_scope.membership.slug}")

    assert render(view) =~ "Profile Member"
    assert viewer_scope.membership.status == :active
  end

  test "active members cannot view a disabled member's profile", %{conn: conn, scope: scope} do
    viewer = create_user("Profile Viewer")
    _viewer_scope = scope |> add_member(viewer, "Profile Viewer")
    profile = create_user("Disabled Profile")
    profile_scope = scope |> add_member(profile, "Disabled Profile")
    {:ok, _membership} = scope |> Membership.disable(profile_scope.membership)
    conn = conn |> recycle() |> log_in_user(viewer)

    assert {:error, {:live_redirect, %{to: "/test-space"}}} =
             live(conn, ~p"/test-space/members/#{profile_scope.membership.slug}")
  end

  test "shows membership age in the info dialog", %{conn: conn, scope: scope} do
    {:ok, view, _html} = live(conn, ~p"/test-space/members/#{scope.membership.slug}")

    refute has_element?(view, "[data-testid='member-info']")

    view |> element("[data-testid='member-info-toggle']") |> render_click()

    assert has_element?(view, "[data-testid='member-info']", "Member for:")

    view |> element("[data-testid='page-done']") |> render_click()

    refute has_element?(view, "[data-testid='member-info']")
  end

  test "shows a numbered profile revision to a reader and redirects when disabled", %{
    conn: conn,
    scope: scope
  } do
    reader = create_user("Profile Reader")
    scope |> add_member(reader, "Profile Reader")
    profile = create_user("Profile Member")
    profile_scope = scope |> add_member(profile, "Profile Member")
    slug = profile_scope.membership.slug
    assert {:ok, page} = scope |> Page.ensure_description(profile_scope.membership)

    assert :ok =
             scope
             |> Lex.DataCase.save_page_revision(
               page,
               %{
                 lexical_state: %{"root" => %{"children" => [], "type" => "root", "version" => 1}},
                 search_text: "Profile description"
               },
               nil
             )

    conn = conn |> recycle() |> log_in_user(reader)
    {:ok, view, _html} = live(conn, ~p"/test-space/members/#{slug}/versions/1")

    assert has_element?(view, "[phx-hook='LexicalRevisionPreview']")
    assert has_element?(view, "#current-page-editor[inert]")
    refute has_element?(view, "button[aria-label='Restore revision']")

    view |> element("[data-testid='page-done']") |> render_click()

    assert_patch(view, ~p"/test-space/members/#{slug}")
    refute has_element?(view, "[phx-hook='LexicalRevisionPreview']")

    render_patch(view, ~p"/test-space/members/#{slug}/versions/1")

    assert {:ok, _membership} = scope |> Membership.disable(profile_scope.membership)
    assert_redirect(view, ~p"/test-space/members")
  end

  test "active members see active endorsement authors and not disabled ones", %{
    conn: conn,
    scope: scope
  } do
    profile = create_user("Endorsed Member")
    profile_scope = scope |> add_member(profile, "Endorsed Member")
    endorser = create_user("Endorsement Author")
    endorser_scope = scope |> add_member(endorser, "Endorsement Author")

    assert {:ok, topic} =
             Topic
             |> Ash.Changeset.for_create(:create, %{name: "Mentoring"}, scope: scope)
             |> Ash.create()

    assert {:ok, _tagging} =
             Tagging.set(
               profile_scope.membership,
               topic,
               endorser_scope.membership,
               %{dimensions: %{}, text: "A thoughtful mentor"},
               scope: endorser_scope
             )

    conn = conn |> recycle() |> log_in_user(profile)

    {:ok, view, _html} =
      live(conn, ~p"/test-space/members/#{profile_scope.membership.slug}")

    assert render(view) =~ "Endorsement Author"

    assert {:ok, _membership} = scope |> Membership.disable(endorser_scope.membership)
    conn = conn |> recycle() |> log_in_user(profile)

    {:ok, view, _html} =
      live(conn, ~p"/test-space/members/#{profile_scope.membership.slug}")

    refute render(view) =~ "Endorsement Author"
    refute render(view) =~ "A thoughtful mentor"
  end

  defp add_member(scope, user, display_name) do
    {:ok, membership} = scope |> Membership.invite(user.id)
    member_scope = %{scope | membership: membership, user: user}
    {:ok, membership} = member_scope |> Membership.accept(membership, display_name)

    %{member_scope | membership: membership}
  end
end
