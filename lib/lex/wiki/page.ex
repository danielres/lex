defmodule Lex.Wiki.Page do
  require Ash.Query

  alias Lex.Accounts.Membership.Checks.ActiveMember
  alias Lex.Accounts.Membership.Checks.HasPrivilege
  alias Lex.Accounts.Membership
  alias Lex.Accounts.User
  alias Lex.Topics.Topic
  alias Lex.Validations.RelationshipInSpace
  alias Lex.Wiki.Page.Changes.SetNameAndSlug
  alias Lex.Wiki.PageLink
  alias Lex.Wiki.PageName
  alias Lex.Wiki.PageSlug

  use Ash.Resource,
    domain: Lex.Wiki,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshPaperTrail.Resource],
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  def save(scope, page, snapshots, metadata),
    do: __MODULE__.Save.run(scope, page, snapshots, metadata)

  def has_backlinks?(scope, page_id) do
    __MODULE__
    |> Ash.Query.for_read(:link_targets, %{}, scope: scope)
    |> Ash.Query.filter(exists(outgoing_links, id == ^page_id))
    |> Ash.exists?(scope: scope)
  end

  @backlinks_page_size 25

  def backlinks(scope, page_id, after_id \\ nil) do
    query = __MODULE__ |> Ash.Query.sort(:id) |> Ash.Query.limit(@backlinks_page_size + 1)
    query = if after_id, do: Ash.Query.filter(query, id > ^after_id), else: query

    with {:ok, %{backlinks: sources}} <-
           get(page_id, scope: scope, load: [backlinks: query]) do
      {sources, remaining} = Enum.split(sources, @backlinks_page_size)
      {:ok, sources, remaining != []}
    end
  end

  postgres do
    table "pages"
    repo Lex.Repo

    custom_indexes do
      index [:id, :space_id], unique: true
    end

    references do
      reference :topic, on_delete: :delete
      reference :membership, on_delete: :delete
    end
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

  code_interface do
    define :get, action: :read, get_by: [:id]
    define :get_link_target, action: :link_targets, get_by: [:id]
    define :list, action: :list
    define :list_link_targets, action: :link_targets
    define :rename, action: :rename, args: [:name]
  end

  actions do
    defaults [:read, :destroy]

    read :list do
      filter expr(is_nil(topic_id) and is_nil(membership_id))
      prepare build(load: [:author, :last_updated_at], sort: :name)
    end

    read :link_targets do
      filter expr(is_nil(membership_id) or membership.status == :active)
      prepare build(load: [:topic, :membership])
    end

    create :create do
      accept [:name]
      require_attributes [:name]

      change relate_actor(:author)
      change SetNameAndSlug
    end

    create :create_for_variant do
      public? false
      accept [:topic_id, :membership_id]

      change relate_actor(:author)
      validate present([:topic_id, :membership_id], exactly: 1)
      validate {RelationshipInSpace, relationship: :topic}
      validate {RelationshipInSpace, relationship: :membership}
    end

    update :rename do
      accept [:name]
      require_attributes [:name]
      require_atomic? false

      change SetNameAndSlug
    end
  end

  policies do
    policy action_type(:read) do
      forbid_unless ActiveMember
      authorize_if expr(is_nil(membership_id) or membership.status == :active)
      authorize_if expr(membership.status == :disabled and space.owner_id == ^actor(:id))
    end

    policy action(:create_for_variant) do
      forbid_if always()
    end

    policy action(:create) do
      authorize_if {HasPrivilege, privilege: :author_shared_content}
    end

    policy action([:rename, :destroy]) do
      forbid_if expr(slug == "home")
      # Only allow direct deletion of standalone wiki pages (not attached to topic/membership)
      forbid_if expr(not is_nil(topic_id) or not is_nil(membership_id))
      authorize_if {HasPrivilege, privilege: :author_shared_content}
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "wiki"

    publish :create, ["pages", :space_id]
    publish :rename, ["pages", :space_id]
    publish_all :destroy, ["pages", :space_id]
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :name, :string do
      public? true
    end

    attribute :slug, Lex.Wiki.PageSlug do
      public? true
    end

    create_timestamp :inserted_at
    update_timestamp :updated_at
  end

  relationships do
    many_to_many :backlinks, __MODULE__ do
      through PageLink
      source_attribute_on_join_resource :target_page_id
      destination_attribute_on_join_resource :source_page_id
      read_action :link_targets
      writable? false
    end

    many_to_many :outgoing_links, __MODULE__ do
      through PageLink
      source_attribute_on_join_resource :source_page_id
      destination_attribute_on_join_resource :target_page_id
      read_action :link_targets
      writable? false
    end

    belongs_to :topic, Topic, attribute_public?: true
    belongs_to :membership, Membership, attribute_public?: true

    belongs_to :author, User do
      allow_nil? false
    end

    belongs_to :space, Lex.Accounts.Space do
      destination_attribute :id
      allow_nil? false
    end
  end

  calculations do
    calculate :last_updated_at,
              :utc_datetime_usec,
              expr(
                fragment(
                  "GREATEST(?, COALESCE((SELECT MAX(updated_at) FROM page_documents WHERE page_id = ?), ?))",
                  updated_at,
                  id,
                  updated_at
                )
              )
  end

  identities do
    identity :unique_topic, [:topic_id]
    identity :unique_membership, [:membership_id]

    identity :unique_slug, [:slug],
      eager_check?: true,
      field_names: [:name],
      message: "Not available"
  end

  def host(
        %Lex.Scope{space: %{id: space_id}} = scope,
        %{__struct__: __MODULE__, space_id: space_id} = page
      ) do
    case page do
      %{membership_id: id} when not is_nil(id) ->
        Membership |> Ash.get(id, scope: scope, not_found_error?: false)

      %{topic_id: id} when not is_nil(id) ->
        Topic |> Ash.get(id, scope: scope, not_found_error?: false)

      _page ->
        {:ok, page}
    end
  end

  def host(%Lex.Scope{}, _page), do: {:ok, nil}

  def description(scope, resource) do
    filter =
      case resource do
        %Topic{id: id} -> %{topic_id: id}
        %Membership{id: id} -> %{membership_id: id}
      end

    __MODULE__
    |> Ash.Query.filter_input(filter)
    |> Ash.read_one(scope: scope)
  end

  def ensure(scope, name) do
    with {:ok, name} <- PageName.normalize(name),
         {:ok, slug} <- PageName.slug(name) do
      scope |> ensure_name_and_slug(name, slug)
    else
      {:error, message} -> invalid_attribute(:name, name, message)
    end
  end

  def ensure!(scope, name) do
    scope
    |> ensure(name)
    |> case do
      {:ok, page} -> page
      {:error, error} -> raise Ash.Error.to_error_class(error)
    end
  end

  def fetch_by_slug(scope, slug) do
    with true <- PageSlug.valid?(slug),
         {:ok, slug} <- Ash.Type.cast_input(PageSlug, slug) do
      scope |> get_by_slug(slug)
    else
      false -> invalid_attribute(:slug, slug, "is not a valid page slug")
      :error -> invalid_attribute(:slug, slug, "is not a valid page slug")
      {:error, error} -> {:error, error}
    end
  end

  defp ensure_name_and_slug(scope, name, slug) do
    scope
    |> get_by_slug(slug)
    |> case do
      {:ok, nil} -> scope |> create_page(name, slug)
      {:ok, %{name: ^name} = page} -> {:ok, page}
      {:ok, _page} -> name_collision(name, slug)
      {:error, error} -> {:error, error}
    end
  end

  defp create_page(scope, name, slug) do
    __MODULE__
    |> Ash.Changeset.for_create(:create, %{name: name}, scope: scope)
    |> Ash.create()
    |> recover_concurrent_create(scope, name, slug)
  end

  defp recover_concurrent_create({:ok, page}, _scope, _name, _slug), do: {:ok, page}

  defp recover_concurrent_create({:error, original_error}, scope, name, slug) do
    scope
    |> get_by_slug(slug)
    |> case do
      {:ok, %{name: ^name} = page} -> {:ok, page}
      {:ok, nil} -> {:error, original_error}
      {:ok, _page} -> name_collision(name, slug)
      {:error, _error} -> {:error, original_error}
    end
  end

  defp get_by_slug(scope, slug) do
    __MODULE__
    |> Ash.Query.filter(slug == ^slug)
    |> Ash.Query.load(:author)
    |> Ash.read_one(scope: scope)
  end

  defp name_collision(name, slug) do
    invalid_attribute(
      :name,
      name,
      "produces the already-used slug #{inspect(slug)}"
    )
  end

  defp invalid_attribute(field, value, message) do
    error =
      Ash.Error.Changes.InvalidAttribute.exception(
        field: field,
        value: value,
        message: message
      )

    {:error, Ash.Error.to_error_class(error)}
  end
end
