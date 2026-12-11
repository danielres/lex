defmodule Lex.Items.ItemType do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Items,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Lex.Accounts.Membership.Checks.{ActiveMember, ActorOwnsSpace}
  alias Lex.Items.Definition

  postgres do
    table "item_types"
    repo Lex.Repo
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:definition]
      change &validate_definition/2
    end

    update :update do
      primary? true
      require_atomic? false
      accept [:definition]
      change &validate_definition/2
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
    attribute :definition, :map, allow_nil?: false
    timestamps()
  end

  relationships do
    belongs_to :space, Lex.Accounts.Space, allow_nil?: false
  end

  def to_definition(type), do: Map.put(type.definition, "id", type.id)

  defp validate_definition(changeset, _context) do
    case Definition.validate(Ash.Changeset.get_attribute(changeset, :definition), nil) do
      {:ok, definition} ->
        Ash.Changeset.change_attribute(changeset, :definition, Definition.payload(definition))

      {:error, message} ->
        Ash.Changeset.add_error(changeset, field: :definition, message: message)
    end
  end
end
