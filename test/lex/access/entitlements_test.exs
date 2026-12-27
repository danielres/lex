defmodule Lex.Access.EntitlementsTest do
  use Lex.DataCase
  alias Lex.Access.{Grant, Invitations, Source, SpaceSource}
  alias Lex.Access.Telegram.Sync
  alias Lex.Accounts.{Identities, Membership}

  test "an invitation waits for verified email and can be revoked independently" do
    owner = create_scope()
    assert :ok = Invitations.invite(owner, "Ada@example.org")
    claims = %{"sub" => "google-1", "email" => "ada@example.org"}
    {:ok, user} = Identities.resolve(:google, claims, nil, nil)
    assert :ok = Invitations.match_verified(user)
    refute Lex.Access.eligible?(user.id, owner.space.id)

    {:ok, returning} =
      Identities.resolve(:google, Map.put(claims, "email_verified", true), nil, nil)

    assert returning.id == user.id
    assert :ok = Invitations.match_verified(user)
    assert Lex.Access.eligible?(user.id, owner.space.id)
    [invite] = Invitations.list(owner)
    assert invite.invited_by_user_id == owner.user.id
    assert :ok = Invitations.revoke(owner, invite.id)
    refute Lex.Access.eligible?(user.id, owner.space.id)
    assert Lex.Access.eligible?(owner.user.id, owner.space.id)
  end

  test "overlapping groups retain access until the final departure and preserve the persona" do
    owner = create_scope()
    other = create_scope("Another space", owner.user)
    first = group("A", [owner, other])
    second = group("B", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 42)
    assert {:error, :replay} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 42)
    identity = Sync.identity(user.id)
    assert :ok = Sync.observe(first, identity, 1, :member)
    assert :ok = Sync.observe(second, identity, 2, :member)
    scope = %Lex.Scope{space: owner.space, user: user}
    {:ok, pending} = Membership.get(scope)
    {:ok, member} = Membership.accept(scope, pending, "Ada")
    {:ok, _} = Membership.set_privileges(owner, member, [:manage_space])
    assert :ok = Sync.observe(first, identity, 3, :absent)
    refute Lex.Access.eligible?(user.id, other.space.id)
    assert {:ok, %{privileges: [:manage_space]}} = Membership.get(scope)
    assert :ok = Sync.observe(second, identity, 4, :absent)
    assert :ok = Sync.observe(second, identity, 2, :member)
    assert {:ok, nil} = Membership.get(scope)
    assert :ok = Sync.observe(second, identity, 5, :member)
    assert {:ok, restored} = Membership.get(scope)
    assert restored.id == member.id
    assert restored.display_name == "Ada"
    assert restored.privileges == Membership.default_privileges()
    assert Enum.count(Ash.read!(Grant, authorize?: false)) == 3
  end

  defp group(title, scopes) do
    source =
      Ash.create!(
        Source,
        %{
          provider: :telegram,
          subject: title,
          title: title,
          available: true,
          claimed_at: DateTime.utc_now()
        },
        authorize?: false
      )

    for scope <- scopes do
      Ash.create!(
        SpaceSource,
        %{source_id: source.id, space_id: scope.space.id, connected_by_user_id: scope.user.id},
        authorize?: false
      )
    end

    source
  end
end
