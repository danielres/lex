defmodule Lex.Wiki.Page.Access do
  use Ash.Policy.SimpleCheck

  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page

  @impl true
  def describe(_options), do: "the actor can edit the document's page"

  @impl true
  def match?(nil, _context, _options), do: {:ok, false}

  def match?(actor, %{changeset: changeset} = context, _options) do
    page_id = Ash.Changeset.get_attribute(changeset, :page_id)

    with {:ok, space_id} <- Ash.Scope.ToOpts.get_tenant(context),
         {:ok, page} <- Page.get(page_id, tenant: space_id, actor: actor, not_found_error?: false) do
      can_edit?(actor, page)
    end
  end

  def can_edit?(_actor, nil), do: {:ok, false}

  def can_edit?(actor, %{topic_id: topic_id, space_id: space_id}) when not is_nil(topic_id) do
    Membership.Access.check_privilege(actor.id, space_id, :edit_topics)
  end

  def can_edit?(actor, %{membership_id: membership_id, space_id: space_id})
      when not is_nil(membership_id) do
    with {:ok, true} <- Membership.Access.check_active_member(actor.id, space_id),
         {:ok, %{status: :active} = membership} <-
           Ash.get(Membership, membership_id, tenant: space_id, authorize?: false) do
      if membership.user_id == actor.id do
        {:ok, true}
      else
        Membership.Access.check_owner(actor.id, space_id)
      end
    else
      {:ok, _} -> {:ok, false}
      {:error, error} -> {:error, error}
    end
  end

  def can_edit?(actor, %{space_id: space_id}) do
    Membership.Access.check_privilege(actor.id, space_id, :edit_pages)
  end
end
