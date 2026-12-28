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

  test "space creation records its owner and creates an invited membership", %{scope: scope} do
    assert scope.space.owner_id == scope.user.id
    assert {:ok, membership} = scope |> Membership.get()
    assert membership.status == :invited
    assert membership.display_name == nil
    assert membership.slug == nil
    assert membership.privileges == [:edit_own_member_page]
  end

  test "reaccepting without a display name retains the normalized identity", %{scope: scope} do
    scope = scope |> activate_owner()
    member = create_user("Member")
    {:ok, membership} = scope |> Membership.invite(member.id)
    member_scope = scope |> membership_scope(member, membership)

    assert {:ok, membership} =
             member_scope |> Membership.accept(membership, "  Téam   Member  ")

    assert membership.status == :active
    assert membership.display_name == "Téam Member"
    assert membership.slug == "téam-member"

    assert {:ok, membership} = scope |> Membership.disable(membership)
    assert membership.status == :disabled
    assert {:ok, membership} = scope |> Membership.reinvite(membership)
    assert {:ok, membership} = member_scope |> Membership.accept(membership, nil)

    assert membership.status == :active
    assert membership.display_name == "Téam Member"
    assert membership.slug == "téam-member"
  end

  test "reaccepting with a display name updates the name and profile slug", %{
    scope: scope
  } do
    scope = activate_owner(scope)
    member = create_user("Member")
    {:ok, invitation} = Membership.invite(scope, member.id)
    member_scope = membership_scope(scope, member, invitation)
    {:ok, membership} = Membership.accept(member_scope, invitation, "Original Name")
    {:ok, disabled} = Membership.disable(scope, membership)
    {:ok, reinvited} = Membership.reinvite(scope, disabled)

    assert {:ok, membership} = Membership.accept(member_scope, reinvited, "  New   Name  ")
    assert membership.status == :active
    assert membership.display_name == "New Name"
    assert membership.slug == "new-name"
  end

  test "stale acceptance cannot overwrite an established identity", %{scope: scope} do
    {:ok, invitation} = scope |> Membership.get()

    assert {:ok, membership} = scope |> Membership.accept(invitation, "First Identity")
    assert {:error, _error} = scope |> Membership.accept(invitation, "Second Identity")

    assert {:ok, reloaded} = scope |> Membership.get(membership.id)
    assert reloaded.display_name == "First Identity"
    assert reloaded.slug == "first-identity"
  end

  test "stale privilege updates cannot overwrite newer privileges", %{scope: scope} do
    scope = scope |> activate_owner()
    member = create_user("Member")
    {:ok, membership} = scope |> Membership.invite(member.id)

    assert {:ok, _membership} =
             scope |> Membership.set_privileges(membership, [:manage_space])

    assert {:error, _error} =
             scope |> Membership.set_privileges(membership, [:manage_members])

    assert {:ok, reloaded} = scope |> Membership.get(membership.id)
    assert reloaded.privileges == [:manage_space]
  end

  test "declining an invitation preserves a declined membership", %{scope: scope} do
    scope = scope |> activate_owner()
    member = create_user("Member")
    {:ok, membership} = scope |> Membership.invite(member.id)
    member_scope = scope |> membership_scope(member, membership)

    assert {:ok, membership} = member_scope |> Membership.decline(membership)
    assert membership.status == :declined
    assert {:ok, membership} = scope |> Membership.reinvite(membership)
    assert membership.status == :invited
  end

  test "the owner cannot decline or disable their membership", %{scope: scope} do
    {:ok, membership} = scope |> Membership.get()

    assert {:error, _error} = scope |> Membership.decline(membership)
    assert {:ok, membership} = scope |> Membership.accept(membership, "Owner")
    assert {:error, _error} = scope |> Membership.disable(membership)
  end

  test "member slugs are unique within a space", %{scope: scope} do
    scope = scope |> activate_owner()
    first_user = create_user("First User")
    second_user = create_user("Second User")

    assert {:ok, first_membership} = scope |> Membership.invite(first_user.id)
    assert {:ok, second_membership} = scope |> Membership.invite(second_user.id)
    first_scope = scope |> membership_scope(first_user, first_membership)
    second_scope = scope |> membership_scope(second_user, second_membership)

    assert {:ok, _membership} =
             first_scope |> Membership.accept(first_membership, "Same Name")

    assert {:error, _error} =
             second_scope |> Membership.accept(second_membership, "Same Name")
  end

  test "the owner can set a member's privileges", %{scope: scope} do
    scope = scope |> activate_owner()
    assert Permissions.effective_privileges(scope) == Privilege.values()

    member = create_user("Member")
    {:ok, membership} = scope |> Membership.invite(member.id)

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
    {:ok, editor_invitation} = owner |> Membership.invite(editor.id)
    {:ok, profile_invitation} = owner |> Membership.invite(profile_user.id)
    editor_scope = owner |> membership_scope(editor, editor_invitation)
    profile_scope = owner |> membership_scope(profile_user, profile_invitation)
    {:ok, editor_membership} = editor_scope |> Membership.accept(editor_invitation, "Editor")
    {:ok, profile} = profile_scope |> Membership.accept(profile_invitation, "Profile")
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
    {:ok, manager_membership} = scope |> Membership.invite(privilege_manager.id)
    {:ok, membership} = scope |> Membership.invite(member.id)
    manager_scope = scope |> membership_scope(privilege_manager, manager_membership)

    assert {:ok, manager_membership} =
             manager_scope |> Membership.accept(manager_membership, "Privilege Manager")

    assert {:ok, manager_membership} =
             scope
             |> Membership.set_privileges(manager_membership, [:manage_privileges])

    manager_scope = %{manager_scope | membership: manager_membership}

    assert {:ok, membership} =
             manager_scope
             |> Membership.set_privileges(membership, [:author_shared_content, :manage_space])

    assert membership.privileges == [:author_shared_content, :manage_space]
  end

  test "privilege managers cannot read declined memberships", %{scope: scope} do
    scope = scope |> activate_owner()
    manager = create_user("Privilege Manager")
    member = create_user("Declined Member")
    {:ok, manager_membership} = scope |> Membership.invite(manager.id)
    {:ok, membership} = scope |> Membership.invite(member.id)
    manager_scope = scope |> membership_scope(manager, manager_membership)
    member_scope = scope |> membership_scope(member, membership)

    {:ok, manager_membership} =
      manager_scope |> Membership.accept(manager_membership, "Privilege Manager")

    {:ok, manager_membership} =
      scope |> Membership.set_privileges(manager_membership, [:manage_privileges])

    {:ok, membership} = member_scope |> Membership.decline(membership)
    manager_scope = %{manager_scope | membership: manager_membership}

    assert {:error, _error} = manager_scope |> Membership.get(membership.id)
  end

  test "ordinary members cannot change privileges", %{scope: scope} do
    scope = scope |> activate_owner()
    first_member = create_user("First Member")
    second_member = create_user("Second Member")
    {:ok, first_membership} = scope |> Membership.invite(first_member.id)
    {:ok, second_membership} = scope |> Membership.invite(second_member.id)
    member_scope = scope |> membership_scope(first_member, first_membership)

    {:ok, first_membership} =
      member_scope |> Membership.accept(first_membership, "First")

    member_scope = %{member_scope | membership: first_membership}

    assert {:error, _error} =
             member_scope
             |> Membership.set_privileges(second_membership, [:manage_privileges])
  end

  test "privilege managers cannot change their own privileges", %{scope: scope} do
    scope = scope |> activate_owner()
    manager = create_user("Privilege Manager")
    {:ok, membership} = scope |> Membership.invite(manager.id)
    manager_scope = scope |> membership_scope(manager, membership)
    {:ok, membership} = manager_scope |> Membership.accept(membership, "Manager")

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

  test "default reads restrict invitations to the owner and honor disabled membership visibility",
       %{
         scope: scope
       } do
    scope = scope |> activate_owner()
    viewer = create_user("Viewer")
    pending_user = create_user("Pending")
    disabled_user = create_user("Disabled")
    {:ok, viewer_membership} = scope |> Membership.invite(viewer.id)
    {:ok, pending_membership} = scope |> Membership.invite(pending_user.id)
    {:ok, disabled_membership} = scope |> Membership.invite(disabled_user.id)
    viewer_scope = scope |> membership_scope(viewer, viewer_membership)
    disabled_scope = scope |> membership_scope(disabled_user, disabled_membership)

    {:ok, viewer_membership} =
      viewer_scope |> Membership.accept(viewer_membership, "Viewer")

    {:ok, disabled_membership} =
      disabled_scope |> Membership.accept(disabled_membership, "Disabled")

    {:ok, disabled_membership} = scope |> Membership.disable(disabled_membership)

    {:ok, viewer_membership} =
      scope
      |> Membership.set_privileges(viewer_membership, [:view_pending_memberships])

    viewer_scope = %{viewer_scope | membership: viewer_membership}

    assert {:ok, own_invitation} = Membership.get(%{scope | user: pending_user, membership: nil})
    assert own_invitation.id == pending_membership.id

    assert %{memberships: []} = Ash.load!(pending_user, :memberships, actor: scope.user)

    assert %{memberships: [%{id: invitation_id}]} =
             Ash.load!(pending_user, :memberships, actor: pending_user)

    assert invitation_id == pending_membership.id
    assert %{memberships: []} = Ash.load!(disabled_user, :memberships, actor: disabled_user)

    owner_entries = Membership.list!(scope)

    assert %{display_name: nil, status: :invited} =
             Enum.find(owner_entries, &(&1.id == pending_membership.id))

    assert {:ok, _} = Membership.get(scope, pending_membership.id)

    viewer_entries = Membership.list!(viewer_scope)

    assert MapSet.new(Enum.map(viewer_entries, & &1.id)) ==
             MapSet.new([scope.membership.id, viewer_membership.id])

    assert {:error, _} = Membership.get(viewer_scope, pending_membership.id)
    assert {:error, _} = Membership.get(viewer_scope, disabled_membership.id)

    {:ok, viewer_membership} =
      Membership.set_privileges(scope, viewer_membership, [:view_disabled_memberships])

    viewer_scope = %{viewer_scope | membership: viewer_membership}

    assert Enum.any?(Membership.list!(viewer_scope), &(&1.id == disabled_membership.id))
    assert {:ok, _} = Membership.get(viewer_scope, disabled_membership.id)

    {:ok, viewer_membership} =
      Membership.set_privileges(scope, viewer_membership, [:manage_members])

    viewer_scope = %{viewer_scope | membership: viewer_membership}

    refute Enum.any?(Membership.list!(viewer_scope), &(&1.id == pending_membership.id))
    assert {:error, _} = Membership.get(viewer_scope, pending_membership.id)

    refute Enum.any?(
             Ash.read!(Lex.Accounts.User, actor: viewer_scope.user),
             &(&1.id == pending_user.id)
           )
  end

  test "invalid lifecycle transitions are rejected", %{scope: scope} do
    {:ok, membership} = scope |> Membership.get()

    assert {:error, _error} = scope |> Membership.disable(membership)
    assert {:ok, membership} = scope |> Membership.accept(membership, "Member")
    assert {:error, _error} = scope |> Membership.decline(membership)
  end

  test "a first acceptance requires a usable display name", %{scope: scope} do
    {:ok, membership} = scope |> Membership.get()

    assert {:error, _error} = scope |> Membership.accept(membership, nil)
    assert {:error, error} = scope |> Membership.accept(membership, "---")

    assert Exception.message(error) =~
             "must contain at least one letter or number"

    assert {:ok, reloaded} = scope |> Membership.get()
    assert reloaded.id == membership.id
    assert reloaded.status == :invited
  end

  defp activate_owner(scope) do
    {:ok, membership} = scope |> Membership.get()
    {:ok, membership} = scope |> Membership.accept(membership, scope.user.dev_key)

    %{scope | membership: membership}
  end

  defp membership_scope(scope, user, membership) do
    %Scope{
      membership: membership,
      space: scope.space,
      user: user
    }
  end
end
