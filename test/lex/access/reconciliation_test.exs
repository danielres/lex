defmodule Lex.Access.ReconciliationTest do
  use ExUnit.Case, async: true
  alias Lex.Access.Reconciliation

  test "only confirmed loss resets privileges" do
    member = %{onboarding_required: false, status: :active}
    assert :none = Reconciliation.transition(member, :eligible)

    assert %{status: :inactive, privileges: [:edit_own_member_page]} =
             Reconciliation.transition(member, :lost)

    assert Reconciliation.transition(member, :unverified) == %{status: :unverified}

    assert Reconciliation.transition(%{member | status: :unverified}, :eligible) == %{
             status: :active
           }

    assert Reconciliation.transition(%{member | status: :disabled}, :eligible) == :none
    assert Reconciliation.transition(nil, :eligible) == :create
  end

  test "reopened onboarding survives verification and loss of eligibility" do
    member = %{slug: "ada", status: :invited, onboarding_required: true}
    assert :none = Reconciliation.transition(member, :eligible)

    for eligibility <- [:unverified, :lost] do
      changes = Reconciliation.transition(member, eligibility)

      assert %{status: :invited} =
               Reconciliation.transition(Map.merge(member, changes), :eligible)
    end
  end

  test "verification expires after an hour" do
    assert Lex.Access.cutoff(~U[2026-10-10 12:00:00Z]) == ~U[2026-10-10 11:00:00Z]
  end
end
