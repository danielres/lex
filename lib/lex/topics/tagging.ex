defmodule Lex.Topics.Tagging do
  alias Lex.Accounts
  alias Lex.Accounts.Membership
  alias Lex.Changes
  alias Lex.Items.Item
  alias Lex.Topics.Dimensions
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Validations
  alias Lex.Wiki.Page

  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Topics,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  require Ash.Query

  postgres do
    table "topic_taggings"
    repo Lex.Repo

    references do
      reference :tagged_by_membership, on_delete: :delete
      reference :topic, on_delete: :delete
      reference :tagged_item, on_delete: :delete, match_with: [space_id: :space_id]
      reference :tagged_page, on_delete: :delete, match_with: [space_id: :space_id]
    end
  end

  actions do
    defaults [:read, :destroy]

    read :list do
      filter expr(exists(tagged_by_membership, true))
    end

    read :topic_members do
      filter expr(
               taggable_type == "membership" and exists(tagged_by_membership, true) and
                 exists(tagged_membership, status == :active)
             )
    end

    read :former_profile do
      public? false

      argument :membership_id, :uuid, allow_nil?: false

      filter expr(
               taggable_type == "membership" and taggable_id == ^arg(:membership_id) and
                 exists(tagged_membership, status != :active and not is_nil(slug))
             )
    end

    create :create do
      accept [
        :dimensions,
        :taggable_id,
        :taggable_type,
        :tagged_by_membership_id,
        :text,
        :topic_id
      ]

      primary? true

      validate attribute_in(:taggable_type, ["membership"])
      validate Tagging.Validations.ValidDimensions
      validate {Validations.RelationshipInSpace, relationship: :tagged_by_membership}
      validate {Validations.RelationshipInSpace, relationship: :tagged_membership}
      validate {Validations.RelationshipInSpace, relationship: :topic}
    end

    create :set_relevancy do
      accept [:tagged_item_id, :tagged_page_id, :topic_id]

      argument :relevancy, :integer do
        allow_nil? false
        constraints min: 1, max: 10
      end

      upsert? true
      upsert_identity :unique_tagging
      upsert_fields [:dimensions]

      change {Changes.RelateActorMembership, attribute: :tagged_by_membership_id}

      validate present([:tagged_item_id, :tagged_page_id], exactly: 1)
      change &set_relevancy_target/2
      change &set_relevancy_dimension/2

      validate {Validations.RelationshipInSpace, relationship: :tagged_item}
      validate {Validations.RelationshipInSpace, relationship: :tagged_page}
      validate {Validations.RelationshipInSpace, relationship: :topic}
    end

    update :update_relevancy do
      accept [:topic_id]
      require_atomic? false

      argument :relevancy, :integer do
        allow_nil? false
        constraints min: 1, max: 10
      end

      validate attribute_in(:taggable_type, ["item", "page"])
      validate {Validations.RelationshipInSpace, relationship: :topic}

      change &set_relevancy_dimension/2
    end

    update :update do
      accept [:dimensions, :text]
      require_atomic? false

      validate attribute_equals(:taggable_type, "membership")
      validate Tagging.Validations.ValidDimensions
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if Membership.Checks.ActiveMember
    end

    policy action(:former_profile) do
      authorize_if Membership.Checks.ActorOwnsSpace
    end

    policy action(:set_relevancy), authorize_if: Membership.Checks.ActiveMember

    policy action(:create) do
      forbid_unless Membership.Checks.ActiveMember
      authorize_if relates_to_actor_via([:tagged_by_membership, :user])
    end

    policy action_type(:update) do
      forbid_unless Membership.Checks.ActiveMember
      authorize_if relates_to_actor_via([:tagged_by_membership, :user])
    end

    policy action_type(:destroy) do
      forbid_unless Membership.Checks.ActiveMember
      authorize_if relates_to_actor_via([:tagged_by_membership, :user])
      authorize_if relates_to_actor_via([:tagged_membership, :user])
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "topics"

    publish :set_relevancy, ["taggings", :taggable_type, :taggable_id]
    publish :set_relevancy, ["taggings", "topic", :topic_id]
    publish :update_relevancy, ["taggings", :taggable_type, :taggable_id]
    publish :update_relevancy, ["taggings", "topic", :topic_id], previous_values?: true
    publish :create, ["taggings", :taggable_type, :taggable_id]
    publish :create, ["taggings", "topic", :topic_id]
    publish :destroy, ["taggings", :taggable_type, :taggable_id]
    publish :destroy, ["taggings", "topic", :topic_id]
    publish :update, ["taggings", :taggable_type, :taggable_id]
    publish :update, ["taggings", "topic", :topic_id]

    publish :update_relevancy, ["taggings", "space", :space_id],
      transform: &__MODULE__.topic_counts_changed/1

    publish :set_relevancy, ["taggings", "space", :space_id],
      transform: &__MODULE__.topic_counts_changed/1

    publish :create, ["taggings", "space", :space_id],
      transform: &__MODULE__.topic_counts_changed/1

    publish :destroy, ["taggings", "space", :space_id],
      transform: &__MODULE__.topic_counts_changed/1
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  attributes do
    uuid_primary_key :id

    attribute :taggable_type, :string, allow_nil?: false
    attribute :taggable_id, :uuid, allow_nil?: false
    attribute :dimensions, :map, allow_nil?: false
    attribute :text, :string

    timestamps()
  end

  relationships do
    belongs_to :space, Accounts.Space, allow_nil?: false

    belongs_to :tagged_by_membership, Membership do
      allow_nil? false
      read_action :active
    end

    belongs_to :topic, Topic, allow_nil?: false
    belongs_to :tagged_item, Item
    belongs_to :tagged_page, Page

    has_one :tagged_membership, Membership do
      source_attribute :taggable_id
      destination_attribute :id
      filter expr(parent(taggable_type) == "membership")
    end
  end

  identities do
    identity :unique_tagging,
             [
               :space_id,
               :taggable_type,
               :taggable_id,
               :tagged_by_membership_id,
               :topic_id
             ]
  end

  def for_target(target, opts) do
    scope = Keyword.fetch!(opts, :scope)

    target
    |> target_query(scope)
    |> Ash.Query.load([:topic, :tagged_by_membership])
    |> Ash.read(scope: scope)
  end

  def profile(scope, %Membership{} = membership, sorting) do
    query = membership |> profile_query(scope) |> Ash.Query.load(:topic)

    with {:ok, taggings} <- Ash.read(query, scope: scope) do
      author_ids = taggings |> Enum.map(& &1.tagged_by_membership_id) |> Enum.uniq()

      {:ok,
       %{
         dimensions: Dimensions.all_for("membership"),
         groups: taggings |> Tagging.Presenter.present(sorting),
         authors: scope |> Accounts.MemberProfile.resolve_by_membership_ids(author_ids)
       }}
    end
  end

  defp profile_query(%Membership{status: :active} = membership, scope) do
    membership |> target_query(scope)
  end

  defp profile_query(%Membership{id: id}, scope) do
    __MODULE__ |> Ash.Query.for_read(:former_profile, %{membership_id: id}, scope: scope)
  end

  defp target_query(target, scope) do
    {taggable_type, taggable_id} = target_ref(target)

    __MODULE__
    |> Ash.Query.for_read(:list, %{}, scope: scope)
    |> Ash.Query.filter(taggable_type == ^taggable_type and taggable_id == ^taggable_id)
  end

  def present_for_topic(%Topic{id: id}, sorting, opts) do
    scope = Keyword.fetch!(opts, :scope)
    active_memberships = Ash.Query.for_read(Membership, :active, %{}, scope: scope)

    query =
      __MODULE__
      |> Ash.Query.for_read(:topic_members, %{}, scope: scope)
      |> Ash.Query.filter(topic_id == ^id)
      |> Ash.Query.load([:tagged_by_membership, tagged_membership: active_memberships])

    with {:ok, taggings} <- Ash.read(query, scope: scope) do
      taggings = Enum.filter(taggings, &match?(%Membership{}, &1.tagged_membership))
      {:ok, Tagging.Presenter.present(taggings, sorting, :tagged_membership)}
    end
  end

  def self_assessment?(tagging) do
    tagging.taggable_type == "membership" and
      tagging.taggable_id == tagging.tagged_by_membership_id
  end

  def endorsement?(tagging) do
    !self_assessment?(tagging)
  end

  def set(target, topic, tagged_by_membership, content, opts) do
    dimensions = dimensions_for(target, tagged_by_membership, content.dimensions)
    text = normalize_text(content.text)

    if empty?(target, tagged_by_membership, dimensions, text) do
      with {:ok, _tagging} <- remove(target, topic, tagged_by_membership, opts) do
        {:ok, nil}
      end
    else
      persist(target, topic, tagged_by_membership, dimensions, text, opts)
    end
  end

  def remove(tagging, opts) do
    scope = Keyword.fetch!(opts, :scope)

    case Ash.destroy(tagging, scope: scope) do
      :ok -> {:ok, tagging}
      {:error, error} -> {:error, error}
    end
  end

  def remove(target, topic, tagged_by_membership, opts) do
    scope = Keyword.fetch!(opts, :scope)

    case get_with_scope(target, topic, tagged_by_membership, scope) do
      {:ok, nil} ->
        {:ok, nil}

      {:ok, tagging} ->
        remove(tagging, opts)

      {:error, error} ->
        {:error, error}
    end
  end

  def get(target, topic, tagged_by_membership, opts) do
    scope = Keyword.fetch!(opts, :scope)
    get_with_scope(target, topic, tagged_by_membership, scope)
  end

  def pub_sub_topic(%Topic{id: id}), do: "topics:taggings:topic:#{id}"

  def pub_sub_topic(target) do
    {taggable_type, taggable_id} = target_ref(target)
    "topics:taggings:#{taggable_type}:#{taggable_id}"
  end

  def subscribe_topic_counts(%Lex.Scope{space: %{id: space_id}}) do
    Phoenix.PubSub.subscribe(Lex.PubSub, "topics:taggings:space:#{space_id}")
  end

  def topic_counts_changed(%{data: %{space_id: space_id}}), do: {:topic_counts_changed, space_id}

  defp persist(target, topic, tagged_by_membership, dimensions, text, opts) do
    scope = Keyword.fetch!(opts, :scope)

    case get_with_scope(target, topic, tagged_by_membership, scope) do
      {:ok, nil} ->
        {taggable_type, taggable_id} = target_ref(target)

        __MODULE__
        |> Ash.Changeset.for_create(
          :create,
          %{
            dimensions: dimensions,
            taggable_id: taggable_id,
            taggable_type: taggable_type,
            tagged_by_membership_id: tagged_by_membership.id,
            text: text,
            topic_id: topic.id
          },
          scope: scope
        )
        |> Ash.create()

      {:ok, tagging} ->
        tagging
        |> Ash.Changeset.for_update(
          :update,
          %{dimensions: dimensions, text: text},
          scope: scope
        )
        |> Ash.update()

      {:error, error} ->
        {:error, error}
    end
  end

  defp get_with_scope(target, topic, tagged_by_membership, scope) do
    {taggable_type, taggable_id} = target_ref(target)

    __MODULE__
    |> Ash.Query.filter(
      taggable_type == ^taggable_type and
        taggable_id == ^taggable_id and
        tagged_by_membership_id == ^tagged_by_membership.id and
        topic_id == ^topic.id
    )
    |> Ash.read_one(scope: scope)
  end

  defp set_relevancy_target(changeset, _context) do
    item_id = Ash.Changeset.get_attribute(changeset, :tagged_item_id)
    page_id = Ash.Changeset.get_attribute(changeset, :tagged_page_id)
    {type, id} = if item_id, do: {"item", item_id}, else: {"page", page_id}

    changeset
    |> Ash.Changeset.force_change_attribute(:taggable_type, type)
    |> Ash.Changeset.force_change_attribute(:taggable_id, id)
  end

  defp set_relevancy_dimension(changeset, _context) do
    relevancy = Ash.Changeset.get_argument(changeset, :relevancy)
    Ash.Changeset.force_change_attribute(changeset, :dimensions, %{"relevancy" => relevancy})
  end

  defp target_ref(%Item{id: id}), do: {"item", id}
  defp target_ref(%Page{id: id}), do: {"page", id}
  defp target_ref(%Membership{id: id}), do: {"membership", id}

  defp dimensions_for(%Membership{} = target, %Membership{} = tagged_by, dimensions) do
    if target.id == tagged_by.id do
      dimensions
      |> Enum.reject(fn {_key, value} -> value in [0, nil] end)
      |> Map.new()
    else
      %{}
    end
  end

  defp empty?(%Membership{} = target, %Membership{} = tagged_by, dimensions, text) do
    if target.id == tagged_by.id do
      dimensions == %{} and is_nil(text)
    else
      is_nil(text)
    end
  end

  defp normalize_text(text) do
    case String.trim(text || "") do
      "" -> nil
      text -> text
    end
  end
end
