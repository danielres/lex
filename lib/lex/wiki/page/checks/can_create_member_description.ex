defmodule Lex.Wiki.Page.Checks.CanCreateMemberDescription do
  use Ash.Policy.SimpleCheck

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Membership.Access

  @impl true
  def describe(_options), do: "the active profile belongs to the actor or the actor owns the space"

  @impl true
  def match?(nil, _context, _options), do: {:ok, false}

  def match?(actor, %{changeset: changeset} = context, _options) do
    membership_id = Ash.Changeset.get_attribute(changeset, :membership_id)

    with {:ok, space_id} <- Ash.Scope.ToOpts.get_tenant(context),
         {:ok, membership} <-
           Ash.get(Membership, membership_id,
             tenant: space_id,
             authorize?: false,
             not_found_error?: false
           ) do
      case membership do
        %{status: :active, user_id: user_id} when user_id == actor.id -> {:ok, true}
        %{status: :active} -> actor.id |> Access.check_owner(space_id)
        _ -> {:ok, false}
      end
    end
  end
end
