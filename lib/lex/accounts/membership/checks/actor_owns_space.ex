defmodule Lex.Accounts.Membership.Checks.ActorOwnsSpace do
  use Ash.Policy.SimpleCheck

  def describe(_options), do: "the viewer owns the current space"

  def match?(nil, _context, _options), do: {:ok, false}

  def match?(actor, context, _options) do
    with {:ok, space_id} <- Ash.Scope.ToOpts.get_tenant(context) do
      Lex.Accounts.Membership.Access.check_owner(actor.id, space_id)
    end
  end
end
