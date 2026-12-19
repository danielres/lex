defmodule Lex.Items.Item do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Items,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Lex.Accounts.Membership
  alias Lex.Changes
  alias Lex.Items.Item
  alias Lex.Validations

  postgres do
    table "items"
    repo Lex.Repo

    custom_indexes do
      index [:id, :space_id], unique: true
    end

    references do
      reference :author, match_with: [space_id: :space_id], match_type: :full
    end

    check_constraints do
      check_constraint [:preset_key, :item_type_id], "items_one_type",
        check: "(preset_key IS NULL) <> (item_type_id IS NULL)",
        message: "choose one item type"
    end
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:preset_key, :item_type_id, :title, :fields]
      validate {Validations.RelationshipInSpace, relationship: :item_type}
      change {Changes.RelateActorMembership, attribute: :author_id}
      change Item.Changes.SetValues
    end

    update :update do
      primary? true
      argument :type_key, :string
      argument :remove_fields, {:array, :string}, default: [], allow_nil?: false
      accept [:title, :fields]
      require_atomic? false
      change optimistic_lock(:version)
      change Item.Changes.SetValues
    end

    destroy :destroy do
      primary? true
    end
  end

  policies do
    policy action_type(:read), authorize_if: Membership.Checks.ActiveMember

    policy action_type([:create, :update, :destroy]) do
      forbid_unless Membership.Checks.ActiveMember
      authorize_if {Membership.Checks.HasPrivilege, privilege: :author_shared_content}
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "items"
    publish :create, [:space_id]
    publish :update, [:space_id]
    publish :destroy, [:space_id]
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  attributes do
    uuid_v7_primary_key :id
    attribute :preset_key, :string
    attribute :title, :string, allow_nil?: false
    attribute :fields, :map, allow_nil?: false, default: %{}
    attribute :provider, :string
    attribute :version, :integer, allow_nil?: false, default: 1
    timestamps()
  end

  relationships do
    belongs_to :space, Lex.Accounts.Space, allow_nil?: false
    belongs_to :item_type, Lex.Items.Type
    belongs_to :author, Membership, allow_nil?: false
  end

  def type_key(item), do: item.preset_key || item.item_type_id
end
