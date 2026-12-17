defmodule Lex.Items.Item do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Items,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias __MODULE__, as: This
  alias Lex.Accounts.Membership
  alias Lex.Accounts.Membership.Checks.{ActiveMember, HasPrivilege}
  alias Lex.Changes.RelateActorMembership
  alias Lex.Validations.RelationshipInSpace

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
      validate {RelationshipInSpace, relationship: :item_type}
      change {RelateActorMembership, attribute: :author_id}
      change This.Changes.SetValues
    end

    update :update do
      primary? true
      accept [:title, :fields]
      require_atomic? false
      change optimistic_lock(:version)
      change This.Changes.SetValues
    end

    destroy :destroy do
      primary? true
    end
  end

  policies do
    policy action_type(:read), authorize_if: ActiveMember

    policy action_type([:create, :update, :destroy]) do
      forbid_unless ActiveMember
      authorize_if {HasPrivilege, privilege: :author_shared_content}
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
    belongs_to :item_type, Lex.Items.ItemType
    belongs_to :author, Membership, allow_nil?: false
  end

  def type_key(item), do: item.preset_key || item.item_type_id
end
