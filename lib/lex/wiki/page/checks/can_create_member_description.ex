defmodule Lex.Wiki.Page.Checks.CanCreateMemberDescription do
  use Ash.Policy.SimpleCheck

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Membership.Access
  alias Lex.Scope

  @impl true
  def describe(_options), do: "the active profile belongs to the actor or the actor owns the space"

  @impl true
  def match?(nil, _context, _options), do: {:ok, false}

  def match?(actor, %{changeset: changeset} = context, _options) do
    profile_id = changeset |> Ash.Changeset.get_attribute(:membership_id)

    with {:ok, space_id} <- Ash.Scope.ToOpts.get_tenant(context),
         {:ok, %Scope{} = scope} <- Access.active_scope(actor, space_id),
         {:ok, %Membership{} = profile} <-
           Ash.get(Membership, profile_id, scope: scope, not_found_error?: false) do
      {:ok, Membership.can_edit_page?(scope, profile)}
    else
      :error -> {:ok, false}
      {:ok, nil} -> {:ok, false}
      {:error, _reason} = error -> error
    end
  end
end
