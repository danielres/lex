defmodule Lex.Wiki.PageRevision do
  @moduledoc false

  require Ash.Query

  alias Lex.Accounts.Membership.Checks.ActiveMember
  alias Lex.Validations.RelationshipInSpace

  use Ash.Resource,
    domain: Lex.Wiki,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "page_revisions"
    repo Lex.Repo

    references do
      reference :page, on_delete: :delete
    end
  end

  actions do
    defaults [:read]

    create :create do
      public? false

      argument :contributor_membership_ids, {:array, :uuid} do
        allow_nil? false
        default []
      end

      accept [
        :content_hash,
        :lexical_state,
        :number,
        :page_id,
        :restored_from_revision_id,
        :search_text
      ]

      change {Lex.Changes.RelateActorMembership, attribute: :saved_by_membership_id}

      change manage_relationship(:contributor_membership_ids, :contributors,
               type: :append,
               authorize?: false
             )

      validate {RelationshipInSpace, relationship: :page}
    end
  end

  policies do
    policy action_type(:read) do
      forbid_unless ActiveMember
      authorize_if expr(is_nil(page.membership_id) or page.membership.status == :active)

      authorize_if expr(
                     page.membership.status == :disabled and page.space.owner_id == ^actor(:id)
                   )
    end

    policy action(:create) do
      forbid_if always()
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "wiki"

    publish :create, ["pages", :space_id]
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :content_hash, :string do
      allow_nil? false
      constraints min_length: 64, max_length: 64
      public? true
    end

    attribute :lexical_state, :map do
      allow_nil? false
      public? true
    end

    attribute :number, :integer do
      allow_nil? false
      constraints min: 1
      public? true
    end

    attribute :restored_from_revision_id, :uuid do
      public? true
    end

    attribute :search_text, :string do
      allow_nil? false
      constraints allow_empty?: true
      public? true
    end

    create_timestamp :inserted_at
  end

  relationships do
    belongs_to :saved_by_membership, Lex.Accounts.Membership do
      allow_nil? false
    end

    belongs_to :page, Lex.Wiki.Page do
      allow_nil? false
      attribute_public? true
    end

    belongs_to :space, Lex.Accounts.Space do
      allow_nil? false
    end

    many_to_many :contributors, Lex.Accounts.Membership do
      through Lex.Wiki.PageRevisionContributor
      source_attribute_on_join_resource :page_revision_id
      destination_attribute_on_join_resource :membership_id
      sort display_name: :asc
    end
  end

  identities do
    identity :unique_page_number, [:page_id, :number]
  end

  def list!(scope, page) do
    __MODULE__
    |> Ash.Query.filter(page_id == ^page.id)
    |> Ash.Query.load([:saved_by_membership, :contributors])
    |> Ash.Query.sort(number: :desc)
    |> Ash.read!(scope: scope)
  end

  def latest_number!(scope, page) do
    __MODULE__
    |> Ash.Query.filter(page_id == ^page.id)
    |> Ash.max!(:number, scope: scope)
  end

  def selection!(scope, page, requested_number) do
    latest_number = latest_number!(scope, page)
    selected_number = requested_number || latest_number
    previous_number = if selected_number, do: selected_number - 1

    numbers =
      [selected_number, previous_number]
      |> Enum.filter(&is_integer/1)
      |> Enum.filter(&(&1 > 0))

    revisions =
      __MODULE__
      |> Ash.Query.filter(page_id == ^page.id and number in ^numbers)
      |> Ash.read!(scope: scope)

    selected = Enum.find(revisions, &(&1.number == selected_number))
    previous = Enum.find(revisions, &(&1.number == previous_number))

    if selected_number != nil and selected == nil do
      raise Ash.Error.Query.NotFound,
        resource: __MODULE__,
        primary_key: %{number: selected_number}
    end

    previous_lexical_state = if previous, do: previous.lexical_state

    %{
      latest_number: latest_number,
      previous_lexical_state: previous_lexical_state,
      selected: selected,
      selected_number: selected_number
    }
  end

  def get(scope, page, revision_id) do
    __MODULE__
    |> Ash.Query.filter(page_id == ^page.id and id == ^revision_id)
    |> Ash.read_one(scope: scope)
  end
end
