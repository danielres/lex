defmodule Lex.Topics.Topic do
  alias Lex.Accounts
  alias Lex.Accounts.Membership.Checks.ActiveMember
  alias Lex.Changes
  alias Lex.Topics.Tagging
  alias Lex.Wiki.Page

  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Topics,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshPaperTrail.Resource],
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "topics"
    repo Lex.Repo
  end

  paper_trail do
    primary_key_type :uuid_v7
    change_tracking_mode :full_diff
    store_action_name? true
    apply_can_read_policy? true
    create_version_on_destroy? false
    on_actions [:rename]
    attributes_as_attributes [:space_id]
    ignore_attributes [:inserted_at, :updated_at]
    mixin {Lex.Updates.History, :version, []}
  end

  actions do
    defaults [:read]

    create :create do
      accept [:name]
      primary? true
      touches_resources [Page]

      change relate_actor(:author)
      change {Changes.GenerateSlug, from: :name}
      change {Page.Changes.CreateDescription, foreign_key: :topic_id}
    end

    update :rename do
      accept [:name]
      primary? true
      require_atomic? false

      change {Changes.GenerateSlug, from: :name}
    end

    destroy :destroy do
      primary? true
      require_atomic? false
      touches_resources [Lex.Topics.Graph]

      change Lex.Topics.Changes.PruneGraph
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if ActiveMember
    end

    policy action(:create) do
      authorize_if ActiveMember
    end

    policy action(:rename) do
      authorize_if ActiveMember
    end

    policy action(:destroy) do
      forbid_unless ActiveMember
      authorize_if relates_to_actor_via([:space, :owner])
      authorize_if relates_to_actor_via([:author])
    end
  end

  def subscribe(scope), do: Phoenix.PubSub.subscribe(Lex.PubSub, updates_topic(scope))
  def unsubscribe(scope), do: Phoenix.PubSub.unsubscribe(Lex.PubSub, updates_topic(scope))

  defp updates_topic(%Lex.Scope{space: %{id: id}}), do: "topics:topics:#{id}"

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "topics"
    publish :create, ["topics", :space_id]
    publish :rename, ["topics", :space_id]
    publish :destroy, ["topics", :space_id]
  end

  preparations do
    prepare build(sort: [name: :asc])
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      constraints min_length: 2, max_length: 24
    end

    attribute :slug, :string do
      allow_nil? false
    end

    timestamps()
  end

  relationships do
    belongs_to :author, Accounts.User, allow_nil?: false
    belongs_to :space, Accounts.Space, allow_nil?: false

    has_many :item_taggings, Tagging do
      filter expr(taggable_type == "item")
    end

    has_many :page_taggings, Tagging do
      filter expr(taggable_type == "page")
    end

    has_many :member_taggings, Tagging do
      filter expr(taggable_type == "membership")
    end
  end

  aggregates do
    count :tagged_item_count, :item_taggings do
      read_action :list
      field :taggable_id
      uniq? true
    end

    count :tagged_page_count, :page_taggings do
      read_action :list
      field :taggable_id
      uniq? true
    end

    count :tagged_member_count, :member_taggings do
      read_action :topic_members
      field :taggable_id
      uniq? true
    end
  end

  def list_for_graph!(scope) do
    __MODULE__
    |> Ash.Query.load([:tagged_item_count, :tagged_page_count, :tagged_member_count])
    |> Ash.read!(scope: scope)
  end

  identities do
    identity :unique_slug, [:space_id, :slug] do
      field_names [:name]
      message "not available"
    end
  end
end
