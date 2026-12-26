defmodule Lex.Items.TypeVisibility do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Items,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  require Ash.Query

  alias Lex.Accounts.Membership.Checks.ActiveMember
  alias Lex.Accounts.Membership.Checks.ActorOwnsSpace
  alias Lex.Items

  postgres do
    table "item_type_visibility"
    repo Lex.Repo

    references do
      reference :space, on_delete: :delete
    end
  end

  code_interface do
    define :set, action: :set, args: [:type_key, :listed]
  end

  actions do
    defaults [:read]

    create :set do
      primary? true
      accept [:type_key, :listed]
      upsert? true
      upsert_identity :unique_type
      upsert_fields [:listed]
      change &check_type/2
    end
  end

  policies do
    policy action_type(:read), authorize_if: ActiveMember

    policy action(:set) do
      forbid_unless ActiveMember
      authorize_if ActorOwnsSpace
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "items"
    publish :set, [:space_id]
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  attributes do
    uuid_v7_primary_key :id
    attribute :type_key, :string, allow_nil?: false
    attribute :listed, :boolean, allow_nil?: false, default: true
  end

  relationships do
    belongs_to :space, Lex.Accounts.Space, allow_nil?: false
  end

  identities do
    identity :unique_type, [:type_key]
  end

  def unlisted?(key, opts) do
    __MODULE__
    |> Ash.Query.filter(type_key == ^key and listed == false)
    |> Ash.exists?(opts)
  end

  def listed?(visibility, key), do: Map.get(visibility, key, true)

  def by_key(scope) do
    with {:ok, records} <- Ash.read(__MODULE__, scope: scope) do
      {:ok, Map.new(records, &{&1.type_key, &1.listed})}
    end
  end

  defp check_type(changeset, %{actor: actor}) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      key = Ash.Changeset.get_attribute(changeset, :type_key)

      case Items.schema(key, actor: actor, tenant: changeset.tenant) do
        {:ok, %{"id" => ^key}} ->
          changeset

        _ ->
          Ash.Changeset.add_error(changeset,
            field: :type_key,
            message: "choose a type in this space"
          )
      end
    end)
  end
end
