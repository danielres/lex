defmodule Lex.Items.Type do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Items,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Lex.Accounts.Membership.Checks.ActiveMember
  alias Lex.Accounts.Membership.Checks.ActorOwnsSpace
  alias Lex.Items.Schema

  postgres do
    table "item_types"
    repo Lex.Repo
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:schema]
      change &validate_schema/2
    end

    update :update do
      primary? true
      require_atomic? false
      accept [:schema]
      change optimistic_lock(:version)
      change &validate_schema/2
    end
  end

  policies do
    policy action_type(:read), authorize_if: ActiveMember

    policy action_type([:create, :update]) do
      forbid_unless ActiveMember
      authorize_if ActorOwnsSpace
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "items"
    publish :create, [:space_id]
    publish :update, [:space_id]
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  attributes do
    uuid_v7_primary_key :id
    attribute :schema, :map, allow_nil?: false
    attribute :version, :integer, allow_nil?: false, default: 1
    timestamps()
  end

  relationships do
    belongs_to :space, Lex.Accounts.Space, allow_nil?: false
  end

  def to_schema(type), do: Map.put(type.schema, "id", type.id)

  defp validate_schema(changeset, _context) do
    case Schema.validate(Ash.Changeset.get_attribute(changeset, :schema), nil) do
      {:ok, schema} ->
        Ash.Changeset.change_attribute(changeset, :schema, Schema.payload(schema))

      {:error, message} ->
        Ash.Changeset.add_error(changeset, field: :schema, message: message)
    end
  end
end
