defmodule Lex.Wiki.Page do
  require Ash.Query

  alias Lex.Accounts.Membership.Checks.ActiveMember
  alias Lex.Accounts.Membership.Checks.HasPrivilege
  alias Lex.Accounts.Membership
  alias Lex.Accounts.User
  alias Lex.Topics.Topic
  alias Lex.Validations.RelationshipInSpace
  alias Lex.Wiki.Page.Access
  alias Lex.Wiki.Page.Changes.SetNameAndSlug
  alias Lex.Wiki.PageSlug
  alias Lex.Wiki.PageName

  use Ash.Resource,
    domain: Lex.Wiki,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshPaperTrail.Resource],
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  def save(scope, page, snapshots, metadata), do: __MODULE__.Save.run(scope, page, snapshots, metadata)

  def can_edit_page?(scope, page), do: Access.can_edit_page?(scope, page)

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

  postgres do
    table "pages"
    repo Lex.Repo

    references do
      reference :topic, on_delete: :delete
      reference :membership, on_delete: :delete
    end
  end

  code_interface do
    define :get, action: :read, get_by: [:id]
    define :list, action: :list
    define :rename, action: :rename, args: [:name]
  end

  actions do
    defaults [:read, :destroy]

    read :list do
      filter expr(is_nil(topic_id) and is_nil(membership_id))
      prepare build(load: [:author, :last_updated_at], sort: :name)
    end

    create :create do
      accept [:name]
      require_attributes [:name]

      change relate_actor(:author)
      change SetNameAndSlug
    end

    create :create_topic_description do
      accept [:topic_id]
      require_attributes [:topic_id]

      change relate_actor(:author)
      validate {RelationshipInSpace, relationship: :topic}
    end

    create :create_member_description do
      accept [:membership_id]
      require_attributes [:membership_id]

      change relate_actor(:author)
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

    policy action(:create_topic_description) do
      authorize_if {HasPrivilege, privilege: :edit_topics}
    end

    policy action(:create_member_description) do
      authorize_if Lex.Wiki.Page.Checks.CanCreateMemberDescription
    end

    policy action(:create) do
      authorize_if {HasPrivilege, privilege: :edit_pages}
    end

    policy action([:rename, :destroy]) do
      forbid_if expr(not is_nil(topic_id) or not is_nil(membership_id))
      authorize_if {HasPrivilege, privilege: :edit_pages}
    end

    policy action(:destroy) do
      forbid_if expr(slug == "home")
      authorize_if {HasPrivilege, privilege: :edit_pages}
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "wiki"

    publish :create, "pages"
    publish :create_topic_description, "pages"
    publish :create_member_description, "pages"
    publish :rename, "pages"
    publish :destroy, "pages"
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

  def description(scope, %Topic{id: id}), do: find_description(scope, :topic_id, id)

  def description(scope, %Membership{id: id}), do: find_description(scope, :membership_id, id)

  def ensure_description(scope, %Topic{id: id} = topic) do
    if scope |> Topic.can_edit_page?(topic) do
      scope |> ensure_description(:create_topic_description, :topic_id, id)
    else
      {:error, :editing_not_permitted}
    end
  end

  def ensure_description(scope, %Membership{id: id} = membership) do
    if scope |> Membership.can_edit_page?(membership) do
      scope |> ensure_description(:create_member_description, :membership_id, id)
    else
      {:error, :editing_not_permitted}
    end
  end

  defp ensure_description(scope, action, field, id) do
    case scope |> find_description(field, id) do
      {:ok, nil} -> scope |> create_description(action, field, id)
      result -> result
    end
  end

  defp create_description(scope, action, field, id) do
    __MODULE__
    |> Ash.Changeset.for_create(action, %{field => id}, scope: scope)
    |> Ash.create()
    |> case do
      {:ok, page} ->
        {:ok, page}

      {:error, error} ->
        case scope |> find_description(field, id) do
          {:ok, %{id: _} = page} -> {:ok, page}
          _ -> {:error, error}
        end
    end
  end

  defp find_description(scope, field, id) do
    __MODULE__
    |> Ash.Query.filter_input(%{field => id})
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
