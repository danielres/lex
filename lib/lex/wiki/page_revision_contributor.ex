defmodule Lex.Wiki.PageRevisionContributor do
  @moduledoc false

  require Ash.Query

  alias Lex.Accounts.Membership.Checks.ActiveMember
  alias Lex.Accounts.Membership.Checks.HasPrivilege
  alias Lex.Validations.RelationshipInSpace

  use Ash.Resource,
    domain: Lex.Wiki,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "page_revision_contributors"
    repo Lex.Repo

    references do
      reference :page_revision, on_delete: :delete
    end
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:page_revision_id, :membership_id]
      validate {RelationshipInSpace, relationship: :page_revision}
      validate {RelationshipInSpace, relationship: :membership}
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if ActiveMember
    end

    policy action(:create) do
      authorize_if {HasPrivilege, privilege: :edit_pages}
    end
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  relationships do
    belongs_to :page_revision, Lex.Wiki.PageRevision do
      allow_nil? false
      primary_key? true
    end

    belongs_to :membership, Lex.Accounts.Membership do
      allow_nil? false
      primary_key? true
    end

    belongs_to :space, Lex.Accounts.Space do
      allow_nil? false
    end
  end

  def membership_ids_by_revision(_scope, []), do: %{}

  def membership_ids_by_revision(scope, revision_ids) do
    __MODULE__
    |> Ash.Query.filter(page_revision_id in ^revision_ids)
    |> Ash.Query.select([:page_revision_id, :membership_id])
    |> Ash.Query.sort(membership_id: :asc)
    |> Ash.read!(scope: scope)
    |> Enum.group_by(& &1.page_revision_id, & &1.membership_id)
  end

end
