defmodule Lex.Accounts.MembershipTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Membership.Permissions
  alias Lex.Accounts.Privilege
  alias Lex.Accounts.Space
  alias Lex.Scope
  alias Lex.Wiki.Page

  setup do
    user = create_user()
    scope = %Scope{user: user}
    space = Space.create!(%{name: "Test Space"}, scope: scope)
    scope = %{scope | space: space}

    {:ok, scope: scope}
  end

  test "space creation records ownership without creating a membership", %{scope: scope} do
    assert scope.space.owner_id == scope.user.id
    assert {:ok, nil} = Membership.get(scope)
    assert {:ok, nil} = Lex.Access.entry(scope)
  end

  test "joining without access is forbidden", %{scope: scope} do
    outsider = %{scope | user: create_user("Outsider")}
    assert {:error, _} = Membership.join(outsider, "Outsider")
    assert {:ok, nil} = Membership.own(outsider)
  end

  test "enabling a membership retains the normalized identity", %{scope: scope} do
    scope = scope |> activate_owner()
    member = create_user("Member")
    member_scope = grant_access(scope, member)

    assert {:ok, membership} =
             member_scope |> Membership.join("  Téam   Member  ")

    assert membership.status == :active
    assert membership.display_name == "Téam Member"
    assert membership.slug == "téam-member"

    assert {:ok, membership} = scope |> Membership.disable(membership)
    assert membership.status == :disabled
    assert {:ok, membership} = scope |> Membership.enable(membership)
    assert membership.status == :active
    assert membership.display_name == "Téam Member"
    assert membership.slug == "téam-member"
  end

  test "duplicate join cannot overwrite an established identity", %{scope: scope} do
    assert {:ok, nil} = Membership.get(scope)

    assert {:ok, membership} = scope |> Membership.join("First Identity")
    assert {:error, _error} = scope |> Membership.join("Second Identity")

    assert {:ok, reloaded} = scope |> Membership.get(membership.id)
    assert reloaded.display_name == "First Identity"
    assert reloaded.slug == "first-identity"
  end

  test "stale privilege updates cannot overwrite newer privileges", %{scope: scope} do
    scope = scope |> activate_owner()
    member = create_user("Member")
    {:ok, membership} = grant_access(scope, member) |> Membership.join(member.dev_key)

    assert {:ok, _membership} =
             scope |> Membership.set_privileges(membership, [:manage_space])

    assert {:error, _error} =
             scope |> Membership.set_privileges(membership, [:manage_members])

    assert {:ok, reloaded} = scope |> Membership.get(membership.id)
    assert reloaded.privileges == [:manage_space]
  end

  test "the owner cannot be disabled", %{scope: scope} do
    assert {:ok, nil} = Membership.get(scope)
    assert {:ok, membership} = scope |> Membership.join("Owner")
    assert {:error, _error} = scope |> Membership.disable(membership)
  end

  test "member slugs are unique within a space", %{scope: scope} do
    scope = scope |> activate_owner()
    first_user = create_user("First User")
    second_user = create_user("Second User")

    first_scope = grant_access(scope, first_user)
    second_scope = grant_access(scope, second_user)

    assert {:ok, _membership} =
             first_scope |> Membership.join("Same Name")

    assert {:error, _error} =
             second_scope |> Membership.join("Same Name")
  end

  test "the owner can set a member's privileges", %{scope: scope} do
    scope = scope |> activate_owner()
    assert Permissions.effective_privileges(scope) == Privilege.values()

    member = create_user("Member")
    {:ok, membership} = grant_access(scope, member) |> Membership.join(member.dev_key)

    assert {:ok, membership} =
             scope
             |> Membership.set_privileges(membership, [
               :manage_members,
               :author_shared_content,
               :manage_members
             ])

    assert membership.privileges == [:author_shared_content, :manage_members]

    {:ok, owner_membership} = scope |> Membership.get()

    assert {:error, _error} =
             scope
             |> Membership.set_privileges(owner_membership, [:author_shared_content])
  end

  test "profile editing can be delegated for active members in the same space", %{scope: scope} do
    owner = scope |> activate_owner()
    editor = create_user("Editor")
    profile_user = create_user("Profile")
    editor_scope = grant_access(owner, editor)
    profile_scope = grant_access(owner, profile_user)
    {:ok, editor_membership} = editor_scope |> Membership.join("Editor")
    {:ok, profile} = profile_scope |> Membership.join("Profile")
    editor_scope = %{editor_scope | membership: editor_membership}

    assert editor_scope |> Page.Host.can_edit_page?(editor_membership)
    assert owner |> Page.Host.can_edit_page?(profile)
    refute editor_scope |> Page.Host.can_edit_page?(profile)

    {:ok, editor_membership} =
      owner |> Membership.set_privileges(editor_membership, [:edit_all_member_pages])

    editor_scope = %{editor_scope | membership: editor_membership}

    assert editor_scope |> Page.Host.can_edit_page?(profile)

    other_space = create_scope("Other Space", create_user("Other Owner"))
    refute editor_scope |> Page.Host.can_edit_page?(other_space.membership)

    {:ok, disabled_profile} = owner |> Membership.disable(profile)
    assert editor_scope |> Page.Host.can_edit_page?(disabled_profile)

    {:ok, disabled_editor} = owner |> Membership.disable(editor_membership)
    editor_scope = %{editor_scope | membership: disabled_editor}
    refute editor_scope |> Page.Host.can_edit_page?(owner.membership)
  end

  test "privilege management can be delegated without granting a role", %{scope: scope} do
    scope = scope |> activate_owner()
    privilege_manager = create_user("Privilege Manager")
    member = create_user("Member")
    manager_scope = grant_access(scope, privilege_manager)
    {:ok, membership} = grant_access(scope, member) |> Membership.join(member.dev_key)

    assert {:ok, manager_membership} =
             manager_scope |> Membership.join("Privilege Manager")

    assert {:ok, manager_membership} =
             scope
             |> Membership.set_privileges(manager_membership, [:manage_privileges])

    manager_scope = %{manager_scope | membership: manager_membership}

    assert {:ok, membership} =
             manager_scope
             |> Membership.set_privileges(membership, [:author_shared_content, :manage_space])

    assert membership.privileges == [:author_shared_content, :manage_space]
  end

  test "ordinary members cannot change privileges", %{scope: scope} do
    scope = scope |> activate_owner()
    first_member = create_user("First Member")
    second_member = create_user("Second Member")
    member_scope = grant_access(scope, first_member)

    {:ok, second_membership} =
      grant_access(scope, second_member) |> Membership.join(second_member.dev_key)

    {:ok, first_membership} =
      member_scope |> Membership.join("First")

    member_scope = %{member_scope | membership: first_membership}

    assert {:error, _error} =
             member_scope
             |> Membership.set_privileges(second_membership, [:manage_privileges])
  end

  test "privilege managers cannot change their own privileges", %{scope: scope} do
    scope = scope |> activate_owner()
    manager = create_user("Privilege Manager")
    manager_scope = grant_access(scope, manager)
    {:ok, membership} = manager_scope |> Membership.join("Manager")

    {:ok, membership} =
      scope |> Membership.set_privileges(membership, [:manage_privileges])

    manager_scope = %{manager_scope | membership: membership}

    assert {:error, _error} =
             manager_scope
             |> Membership.set_privileges(membership, [
               :author_shared_content,
               :manage_privileges
             ])
  end

  test "memberships are isolated by space", %{scope: scope} do
    scope = scope |> activate_owner()
    other_scope = %Scope{user: scope.user}
    other_space = Space.create!(%{name: "Other Space"}, scope: other_scope)
    other_scope = %{other_scope | space: other_space} |> activate_owner()

    assert {:ok, first_membership} = scope |> Membership.get(scope.membership.id)
    assert {:ok, second_membership} = other_scope |> Membership.get(other_scope.membership.id)

    refute first_membership.id == second_membership.id
    assert first_membership.space_id == scope.space.id
    assert second_membership.space_id == other_scope.space.id
    assert {:error, _} = Membership.get(scope, second_membership.id)
  end

  test "default reads exclude disabled memberships and unjoined users", %{scope: scope} do
    scope = activate_owner(scope)
    viewer_scope = grant_access(scope, create_user("Viewer"))
    pending = grant_access(scope, create_user("Pending"))
    disabled_scope = grant_access(scope, create_user("Disabled"))
    {:ok, viewer_membership} = Membership.join(viewer_scope, "Viewer")
    viewer_scope = %{viewer_scope | membership: viewer_membership}
    {:ok, member} = Membership.join(disabled_scope, "Disabled")
    {:ok, disabled_membership} = Membership.disable(scope, member)
    assert {:ok, nil} = Membership.own(pending)
    assert %{memberships: []} = Ash.load!(pending.user, :memberships, actor: pending.user)

    assert %{memberships: []} =
             Ash.load!(disabled_scope.user, :memberships, actor: disabled_scope.user)

    assert length(Membership.list!(scope)) == 3

    viewer_entries = Membership.list!(viewer_scope)

    assert MapSet.new(Enum.map(viewer_entries, & &1.id)) ==
             MapSet.new([scope.membership.id, viewer_membership.id])

    assert {:error, _} = Membership.get(viewer_scope, disabled_membership.id)

    {:ok, viewer_membership} =
      Membership.set_privileges(scope, viewer_membership, [:view_disabled_memberships])

    viewer_scope = %{viewer_scope | membership: viewer_membership}

    assert Enum.any?(Membership.list!(viewer_scope), &(&1.id == disabled_membership.id))
    assert {:ok, _} = Membership.get(viewer_scope, disabled_membership.id)

    {:ok, viewer_membership} =
      Membership.set_privileges(scope, viewer_membership, [:manage_members])

    viewer_scope = %{viewer_scope | membership: viewer_membership}

    assert {:ok, _} = Membership.get(viewer_scope, disabled_membership.id)

    refute Enum.any?(
             Ash.read!(Lex.Accounts.User, actor: viewer_scope.user),
             &(&1.id == pending.user.id)
           )
  end

  test "joining requires a usable display name", %{scope: scope} do
    assert {:ok, nil} = Membership.get(scope)

    assert {:error, _error} = scope |> Membership.join(nil)
    assert {:error, error} = scope |> Membership.join("---")

    assert Exception.message(error) =~
             "must contain at least one letter or number"

    assert {:ok, nil} = Membership.get(scope)
  end

  defp activate_owner(scope) do
    assert {:ok, nil} = Membership.get(scope)
    {:ok, membership} = scope |> Membership.join(scope.user.dev_key)

    %{scope | membership: membership}
  end
end
