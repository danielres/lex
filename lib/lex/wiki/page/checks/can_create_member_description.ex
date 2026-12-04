defmodule Lex.Wiki.Page.Checks.CanCreateMemberDescription do
  use Ash.Policy.SimpleCheck

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Membership.Access
  alias Lex.Scope

  @impl true
  def describe(_options), do: "the active profile belongs to the actor or the actor owns the space"

  @impl true
  def match?(nil, _context, _options), do: {:ok, false}

  def match?(_actor, %{changeset: %{tenant: nil}}, _options), do: {:ok, false}

  def match?(actor, %{changeset: changeset}, _options) do
    space_id = changeset.tenant
    profile_id = changeset |> Ash.Changeset.get_attribute(:membership_id)

    with {:ok, %Scope{} = scope} <- Access.fetch_scope(actor, space_id),
         {:ok, %Membership{} = profile} <-
           Ash.get(Membership, profile_id, scope: scope, not_found_error?: false) do
      {:ok, Membership.can_edit_page?(scope, profile)}
    else
      {:ok, nil} -> {:ok, false}
      {:error, _reason} = error -> error
    end
  end
end
