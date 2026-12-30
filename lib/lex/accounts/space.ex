defmodule Lex.Accounts.Space do
  alias Lex.Accounts.Membership
  alias Lex.Accounts.Space.Changes.SetSlug
  alias Lex.Accounts.User
  alias Lex.Items.Item
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Router.ReservedSlugs
  alias Utils.Slugify

  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Accounts,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "spaces"
    repo Lex.Repo
  end

  code_interface do
    define :create, action: :create
    define :get_by_slug, action: :read, get_by: [:slug]
    define :list, action: :list
  end

  actions do
    defaults [:read, :destroy]

    update :update do
      primary? true
      accept :*
      require_atomic? false
    end

    create :create do
      accept [:name, :description]

      change relate_actor(:owner)
      change SetSlug
    end

    read :list do
      prepare build(sort: :name)
    end
  end

  validations do
    validate &validate_reserved_slug/2, on: [:create, :update]
  end

  attributes do
    uuid_v7_primary_key :id
    timestamps()

    attribute :name, :string do
      public? true
      allow_nil? false
    end

    attribute :slug, :string do
      public? true
      allow_nil? false
    end

    attribute :description, :string do
      public? true
      allow_nil? true
    end
  end

  relationships do
    belongs_to :owner, User do
      allow_nil? false
    end

    has_many :direct_grants, Lex.Access.Grant, destination_attribute: :space_id
    has_many :source_links, Lex.Access.SpaceSource, destination_attribute: :space_id

    has_one :owner_membership, Membership do
      destination_attribute :space_id
      filter expr(user_id == parent(owner_id))
    end

    has_many :memberships, Membership do
      destination_attribute :space_id
      default_sort inserted_at: :asc
    end

    has_many :pages, Page do
      destination_attribute :space_id
      default_sort inserted_at: :asc
    end

    has_many :topics, Topic do
      destination_attribute :space_id
    end

    has_many :items, Item do
      destination_attribute :space_id
    end

    many_to_many :members, Lex.Accounts.User do
      through Lex.Accounts.Membership
      source_attribute_on_join_resource :space_id
      destination_attribute_on_join_resource :user_id
    end
  end

  aggregates do
    count :active_memberships_count, :memberships do
      filter expr(status == :active)
    end

    count :pages_count, :pages do
      filter expr(is_nil(topic_id) and is_nil(membership_id))
    end

    count :topics_count, :topics
    count :items_count, :items
  end

  identities do
    identity :unique_slug, [:slug],
      eager_check?: true,
      field_names: [:name],
      message: "Not available"
  end

  defp validate_reserved_slug(changeset, _context) do
    name = changeset.attributes[:name]
    slug = changeset.attributes[:slug]

    cond do
      is_binary(name) and ReservedSlugs.reserved?(Slugify.generate(name)) ->
        {:error, field: :name, message: "This space name is reserved"}

      is_binary(slug) and ReservedSlugs.reserved?(String.downcase(slug)) ->
        {:error, field: :slug, message: "This space slug is reserved"}

      true ->
        :ok
    end
  end
end
