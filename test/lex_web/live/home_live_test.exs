defmodule LexWeb.HomeLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Access
  alias Lex.Accounts.Identities
  alias Lex.Accounts.Space

  setup :authenticate

  test "linked users can discover a missed Telegram membership from Home", %{
    conn: conn,
    current_user: user
  } do
    set_test_env("TELEGRAM_BOT_TOKEN", "123456:example")
    owner = create_scope("Garden", create_user("Owner"))
    {:ok, _} = Identities.resolve(:telegram, %{"sub" => 123}, user, 1)

    source = Lex.DataCase.telegram_group("Garden", [owner])

    {:ok, view, _} = live(conn, ~p"/")
    view |> element("[data-testid=refresh-access]") |> render_click()
    assert has_element?(view, "[data-testid=refresh-access][disabled]")
    assert [job] = Ash.read!(Access.Verification, authorize?: false)
    assert job.source_id == source.id
    identity = Access.Telegram.Sync.identity(user.id)
    assert job.external_identity_id == identity.id
    :ok = Access.Telegram.Sync.observe(source, identity, {1, 1}, :member)
    assert has_element?(view, "[data-testid=space]", "Garden")
  end

  test "lists existing spaces and creates a space", %{
    conn: conn,
    current_user: current_user
  } do
    scope = %Lex.Scope{user: current_user}
    existing_space = Space.create!(%{name: "Existing Space"}, scope: scope)

    {:ok, view, _html} = live(conn, ~p"/")

    refute has_element?(view, "[data-testid=refresh-access]")
    refute has_element?(view, "[data-testid='space-creation-form']")

    assert has_element?(
             view,
             "[data-testid='space'][href='/#{existing_space.slug}']",
             "Existing Space"
           )

    assert has_element?(
             view,
             "[data-testid='space'][href='/#{existing_space.slug}']",
             "Choose a display name"
           )

    view
    |> element("[data-testid='show-space-form']")
    |> render_click()

    refute has_element?(view, "[data-testid='space']")
    assert has_element?(view, "[data-testid='space-creation-form']")
    refute has_element?(view, "[data-testid='space-creation-form'] input[name='space[slug]']")

    view
    |> form("[data-testid='space-creation-form']", space: %{name: "Discarded Space"})
    |> render_change()

    view
    |> element("[data-testid='cancel-space-creation']")
    |> render_click()

    assert has_element?(view, "[data-testid='space']", "Existing Space")
    refute has_element?(view, "[data-testid='space-creation-form']")

    view
    |> element("[data-testid='show-space-form']")
    |> render_click()

    refute render(element(view, "[data-testid='space-creation-form']")) =~ "Discarded Space"

    view
    |> form("[data-testid='space-creation-form']",
      space: %{
        name: "New Space",
        description: "A new place to write"
      }
    )
    |> render_submit()

    assert_redirect(view, ~p"/new-space/join")

    assert [
             %{space: %{name: "Existing Space"}, onboarding?: true},
             %{space: %{name: "New Space"}, onboarding?: true}
           ] = Lex.Access.Account.available_spaces(scope)

    assert Ash.load!(scope.user, :memberships, scope: scope).memberships == []
  end
end
