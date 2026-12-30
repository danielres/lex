defmodule Lex.Access.EligibilityTest do
  use Lex.DataCase
  alias Lex.Access.{Grant, WhitelistedEmails}
  alias Lex.Access.Telegram.Sync
  alias Lex.Accounts.{ExternalIdentity, Identities, Membership}

  test "whitelisting and verified matching are separate from joining" do
    owner = create_scope()
    assert :ok = WhitelistedEmails.add(owner, "Ada@example.org")
    claims = %{"sub" => "google-1", "email" => "ada@example.org"}
    {:ok, user} = Identities.resolve(:google, claims, nil, nil)
    refute Lex.Access.eligible?(user.id, owner.space.id)
    [pending] = WhitelistedEmails.list(owner)
    assert pending.inserted_at
    refute pending.matched_at
    refute pending.matched_user_id

    {:ok, returning} =
      Identities.resolve(:google, Map.put(claims, "email_verified", true), nil, nil)

    assert returning.id == user.id
    assert Lex.Access.eligible?(user.id, owner.space.id)
    [entry] = WhitelistedEmails.list(owner)
    assert entry.id == pending.id
    assert entry.inserted_at == pending.inserted_at
    assert entry.matched_user_id == user.id
    assert entry.matched_at
    scope = %Lex.Scope{space: owner.space, user: user}
    {:ok, membership} = Membership.get(scope)
    assert is_nil(membership)
    {:ok, joined} = Membership.join(scope, "Ada")
    assert DateTime.compare(joined.joined_at, entry.matched_at) in [:eq, :gt]
    assert entry.added_by_user_id == owner.user.id
    assert :ok = WhitelistedEmails.remove(owner, entry.id)
    refute Lex.Access.eligible?(user.id, owner.space.id)
    assert Lex.Access.eligible?(owner.user.id, owner.space.id)
  end

  test "a failed grant rolls back the Google identity and whitelist match" do
    owner = create_scope()
    claims = %{"sub" => "original", "email" => "ada@example.org", "email_verified" => true}
    :ok = WhitelistedEmails.add(owner, claims["email"])
    {:ok, _} = Identities.resolve(:google, claims, nil, nil)

    # Keep the existing grant so matching this address again fails on the unique index.
    [entry] = WhitelistedEmails.list(owner)
    Ash.update!(entry, %{matched_at: nil, matched_user_id: nil}, authorize?: false)

    assert_raise Ash.Error.Invalid, fn ->
      Identities.resolve(:google, %{claims | "sub" => "other"}, nil, nil)
    end

    assert [%{subject: "original"}] = Ash.read!(ExternalIdentity, authorize?: false)
    assert [%{matched_at: nil, matched_user_id: nil}] = WhitelistedEmails.list(owner)
  end

  test "a changed Google address revokes access without transferring the grant" do
    owner = create_scope()
    claims = %{"sub" => "original", "email" => "ada@example.org", "email_verified" => true}
    {:ok, user} = Identities.resolve(:google, claims, nil, nil)
    :ok = WhitelistedEmails.add(owner, claims["email"])
    refute Lex.Access.eligible?(user.id, owner.space.id)
    {:ok, _} = Identities.resolve(:google, claims, nil, nil)
    assert Lex.Access.eligible?(user.id, owner.space.id)

    {:ok, _} = Identities.resolve(:google, %{claims | "email" => "new@example.org"}, nil, nil)
    refute Lex.Access.eligible?(user.id, owner.space.id)
    {:ok, other} = Identities.resolve(:google, %{claims | "sub" => "other"}, nil, nil)
    refute Lex.Access.eligible?(other.id, owner.space.id)
  end

  test "losing Google verification revokes only the email grant" do
    owner = create_scope()
    space_id = owner.space.id
    claims = %{"sub" => "google-1", "email" => "ada@example.org", "email_verified" => true}
    :ok = WhitelistedEmails.add(owner, claims["email"])
    {:ok, user} = Identities.resolve(:google, claims, nil, nil)
    assert Lex.Access.eligible?(user.id, space_id)

    group = telegram_group("Hikers", [owner])
    {:ok, _} = Identities.resolve(:telegram, %{"sub" => 123}, user, 1)
    identity = Sync.identity(user.id)
    :ok = Sync.observe(group, identity, {1, 1}, :member)
    :ok = Lex.Access.Changes.subscribe(%Lex.Scope{user: user})

    {:ok, _} = Identities.resolve(:google, %{claims | "email_verified" => false}, nil, nil)
    assert_receive {Lex.Access.Changes, [^space_id]}
    assert Lex.Access.eligible?(user.id, space_id)

    :ok = Sync.observe(group, identity, {1, 2}, :absent)
    refute Lex.Access.eligible?(user.id, space_id)
  end

  test "overlapping groups retain access until the final departure and preserve the persona" do
    owner = create_scope()
    other = create_scope("Another space", owner.user)
    first = telegram_group("A", [owner, other])
    second = telegram_group("B", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 42)
    assert {:error, :replay} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 42)
    identity = Sync.identity(user.id)
    assert :ok = Sync.observe(first, identity, {1, 1}, :member)
    assert :ok = Sync.observe(second, identity, {1, 2}, :member)
    scope = %Lex.Scope{space: owner.space, user: user}
    assert {:ok, nil} = Membership.get(scope)
    {:ok, member} = Membership.join(scope, "Ada")
    {:ok, _} = Membership.set_privileges(owner, member, [:manage_space])
    assert :ok = Sync.observe(first, identity, {1, 3}, :absent)
    refute Lex.Access.eligible?(user.id, other.space.id)
    assert {:ok, %{privileges: [:manage_space]}} = Membership.get(scope)
    assert :ok = Sync.observe(second, identity, {1, 4}, :absent)
    assert :ok = Sync.observe(second, identity, {1, 2}, :member)
    assert {:ok, nil} = Membership.get(scope)

    assert {:ok, false} =
             Membership.Permissions.check_privilege(user, owner.space.id, :manage_space)

    assert {:ok, %{status: :active, privileges: [:manage_space]}} =
             Membership.get(owner, member.id)

    assert :ok = Sync.observe(second, identity, {1, 5}, :member)
    assert {:ok, restored} = Membership.get(scope)
    assert restored.id == member.id
    assert %DateTime{} = member.joined_at
    assert restored.joined_at == member.joined_at
    assert restored.display_name == "Ada"
    assert restored.privileges == [:manage_space]
    assert Enum.count(Ash.read!(Grant, authorize?: false)) == 3
  end

  test "enabling a membership and restoring access are independent" do
    owner = create_scope()
    source = telegram_group("Hikers", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    identity = Sync.identity(user.id)
    scope = %Lex.Scope{space: owner.space, user: user}
    :ok = Sync.observe(source, identity, {1, 1}, :member)
    {:ok, member} = Membership.join(scope, "Bob")
    {:ok, member} = Membership.set_privileges(owner, member, [:manage_members])
    {:ok, disabled} = Membership.disable(owner, member)

    :ok = Sync.observe(source, identity, {1, 2}, :absent)
    :ok = Sync.observe(source, identity, {1, 3}, :member)
    assert :denied = Lex.Access.entry(scope)
    assert [] == Lex.Access.Account.available_spaces(scope)
    assert {:error, _} = Membership.join(scope, "Bob again")

    :ok = Sync.observe(source, identity, {1, 4}, :absent)
    {:ok, enabled} = Membership.enable(owner, disabled)
    assert :denied = Lex.Access.entry(scope)
    :ok = Sync.observe(source, identity, {1, 5}, :member)
    assert {:ok, restored} = Lex.Access.entry(scope)
    assert restored.id == enabled.id
    assert restored.privileges == [:manage_members]
    assert [%{onboarding?: false}] = Lex.Access.Account.available_spaces(scope)
  end

  test "expiry blocks access until verification succeeds" do
    owner = create_scope()
    source = telegram_group("Hikers", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    identity = Sync.identity(user.id)
    scope = %Lex.Scope{space: owner.space, user: user}
    :ok = Sync.observe(source, identity, {1, 1}, :member)
    {:ok, member} = Membership.join(scope, "Bob")
    [grant] = Ash.read!(Grant, authorize?: false)

    Ash.update!(grant, %{last_verified_at: Lex.Access.cutoff()},
      action: :verify,
      authorize?: false
    )

    assert :denied = Lex.Access.entry(scope)
    :ok = Lex.Access.SourceGrants.expire()
    :ok = Sync.observe(source, identity, {1, 2}, :member)
    assert {:ok, restored} = Lex.Access.entry(scope)
    assert restored.id == member.id
  end

  test "renewals and temporary failures stay quiet until eligibility changes" do
    owner = create_scope()
    source = telegram_group("Group", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    identity = Sync.identity(user.id)
    :ok = Sync.observe(source, identity, {1, 1}, :member)
    [grant] = Ash.read!(Grant, authorize?: false)
    previous = DateTime.add(DateTime.utc_now(), -60, :second)
    Ash.update!(grant, %{last_verified_at: previous}, action: :verify, authorize?: false)
    :ok = Lex.Access.Changes.subscribe(%Lex.Scope{user: user})

    :ok = Sync.observe(source, identity, {1, 2}, :member)
    renewed = Ash.get!(Grant, grant.id, authorize?: false)
    assert DateTime.after?(renewed.last_verified_at, previous)
    :ok = Sync.observe(source, identity, {1, 3}, :unknown)
    refute_received {Lex.Access.Changes, [_space_id]}

    Ash.update!(renewed, %{last_verified_at: Lex.Access.cutoff()},
      action: :verify,
      authorize?: false
    )

    :ok = Sync.observe(source, identity, {1, 4}, :member)
    assert_receive {Lex.Access.Changes, [_space_id]}
    assert Lex.Access.eligible?(user.id, owner.space.id)
  end

  test "expired grants disappear from access details while another grant keeps access" do
    owner = create_scope()
    user = create_user("Ada")
    scope = grant_access(owner, user)
    {:ok, member} = Membership.join(scope, "Ada")
    source = telegram_group("Group", [owner])
    {:ok, _} = Identities.resolve(:telegram, %{"sub" => 123}, user, 1)
    identity = Sync.identity(user.id)
    :ok = Sync.observe(source, identity, {1, 1}, :member)
    origins = Lex.Access.origins(owner, [member])
    assert {:telegram, "Group"} in origins[user.id]

    grant = Enum.find(Ash.read!(Grant, authorize?: false), &(&1.source_id == source.id))

    Ash.update!(grant, %{last_verified_at: Lex.Access.cutoff()},
      action: :verify,
      authorize?: false
    )

    :ok = Lex.Access.Changes.subscribe(scope)
    assert :ok = Lex.Access.SourceGrants.expire()
    assert_receive {Lex.Access.Changes, [_space_id]}
    assert is_nil(Ash.get!(Grant, grant.id, authorize?: false).last_verified_at)
    assert :ok = Lex.Access.SourceGrants.expire()
    refute_received {Lex.Access.Changes, [_space_id]}
    assert Lex.Access.eligible?(user.id, owner.space.id)
    assert [%{groups: []}] = Lex.Access.Account.spaces(%{scope | membership: member})
    assert [{:direct, _}] = Lex.Access.origins(owner, [member])[user.id]

    {:ok, _} = Membership.disable(owner, member)
    :ok = Sync.observe(source, identity, {1, 2}, :member)
    assert {:ok, %{status: :disabled}} = Membership.get(scope)
  end

  test "absence stops polling until rediscovery or a join" do
    owner = create_scope()
    source = telegram_group("Group", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    identity = Sync.identity(user.id)
    :ok = Sync.observe(source, identity, {1, 1}, :absent)
    [job] = Ash.read!(Lex.Access.Verification, authorize?: false)
    assert is_nil(job.next_check_at)
    assert job.last_update_id == 1

    :ok = Sync.refresh_user(user.id)
    assert Ash.get!(Lex.Access.Verification, job.id, authorize?: false).next_check_at
    :ok = Sync.observe(source, identity, {1, 2}, :absent)
    :ok = Sync.observe(source, identity, {1, 3}, :member)
    assert Ash.get!(Lex.Access.Verification, job.id, authorize?: false).next_check_at
    assert Lex.Access.eligible?(user.id, owner.space.id)
  end

  test "discovery preserves pending checks and provider backoff" do
    owner = create_scope()
    source = telegram_group("Group", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    identity = Sync.identity(user.id)
    :ok = Sync.refresh_user(user.id)
    [pending] = Ash.read!(Lex.Access.Verification, authorize?: false)
    :ok = Sync.refresh_user(user.id)

    assert Ash.get!(Lex.Access.Verification, pending.id, authorize?: false).next_check_at ==
             pending.next_check_at

    :ok = Sync.observe(source, identity, {1, 1}, {:retry, 1200})
    retry = Ash.get!(Lex.Access.Verification, pending.id, authorize?: false)
    :ok = Sync.refresh_user(user.id)
    :ok = Sync.refresh_source(source)
    job = Ash.get!(Lex.Access.Verification, pending.id, authorize?: false)
    assert job.next_check_at == retry.next_check_at
    assert job.failures == 1
  end

  defp use_test_provider do
    previous = Application.fetch_env(:lex, :telegram_provider)
    Application.put_env(:lex, :telegram_provider, __MODULE__)

    on_exit(fn ->
      case previous do
        {:ok, provider} -> Application.put_env(:lex, :telegram_provider, provider)
        :error -> Application.delete_env(:lex, :telegram_provider)
      end
    end)
  end

  @tag capture_log: true
  test "a verification exception leaves the worker alive to finish the batch" do
    use_test_provider()
    owner = create_scope()
    telegram_group("Failing", [owner])
    working = telegram_group("Working", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    :ok = Sync.refresh_user(user.id)

    assert :ok = Sync.run_due()
    assert [grant] = Ash.read!(Grant, authorize?: false)
    assert grant.source_id == working.id
  end

  test "a full verification batch requests another pass without waiting" do
    use_test_provider()
    owner = create_scope()
    for id <- 1..41, do: telegram_group("Batch #{id}", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    :ok = Sync.refresh_user(user.id)

    assert :more = Sync.run_due()
    assert :ok = Sync.run_due()
    jobs = Ash.read!(Lex.Access.Verification, authorize?: false)
    assert length(jobs) == 41
    assert Enum.all?(jobs, &is_nil(&1.next_check_at))
  end

  test "verification skips groups only after the last space disconnects" do
    use_test_provider()
    owner = create_scope()
    other = create_scope("Another space", owner.user)
    shared = telegram_group("Shared", [owner, other])
    single = telegram_group("Single", [owner])
    telegram_group("Unused", [])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    :ok = Sync.refresh_user(user.id)
    jobs = Ash.read!(Lex.Access.Verification, authorize?: false)
    assert Enum.sort(Enum.map(jobs, & &1.source_id)) == Enum.sort([shared.id, single.id])

    :ok = Lex.Access.Telegram.Groups.disconnect(owner, shared.id)
    :ok = Lex.Access.Telegram.Groups.disconnect(owner, single.id)
    :ok = Sync.run_due()
    assert [grant] = Ash.read!(Grant, authorize?: false)
    assert grant.source_id == shared.id
    assert Lex.Access.eligible?(user.id, other.space.id)
  end

  def check("Failing", _user), do: raise("verification failed")
  def check("Batch " <> _id, _user), do: :absent
  def check(_group, _user), do: :member
end
