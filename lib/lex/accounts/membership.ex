defmodule Lex.Accounts.Membership do
  require Ash.Query

  alias Lex.Accounts.Membership.Access
  alias Lex.Accounts.Membership.Changes.SetIdentity
  alias Lex.Accounts.Membership.Checks.ActiveMember
  alias Lex.Accounts.Membership.Checks.CanSetPrivileges
  alias Lex.Accounts.Membership.Checks.HasPrivilege
  alias Lex.Accounts.Membership.Validations.OwnerMustRemainMember
  alias Lex.Accounts.Privilege
  alias Lex.Accounts.Space
  alias Lex.Accounts.User
  alias Lex.Wiki.Page

  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Accounts,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshPaperTrail.Resource],
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "memberships"
    repo Lex.Repo

    custom_indexes do
      index [:id, :space_id], unique: true
    end

    references do
      reference :space, on_delete: :delete
      reference :user, on_delete: :delete
    end
  end

  paper_trail do
    primary_key_type :uuid_v7
    change_tracking_mode :full_diff
    store_action_name? true
    apply_can_read_policy? true
    create_version_on_destroy? false
    on_actions [:accept]
    attributes_as_attributes [:space_id]
    ignore_attributes [:inserted_at, :updated_at, :privileges, :version]
    mixin {Lex.Updates.History, :membership_version, []}
  end

  code_interface do
    define :get_active_by_slug, action: :active, get_by: [:slug]
  end

  actions do
    defaults [:read]

    read :current_user do
      multitenancy :bypass

      filter expr(status in [:active, :invited])
      prepare build(sort: :inserted_at)
    end

    read :active do
      filter expr(status == :active)
      prepare build(load: :user, sort: [:display_name, :inserted_at])
    end

    read :own do
      filter expr(user_id == ^actor(:id))
    end

    create :invite do
      accept [:user_id]
    end

    update :accept do
      require_atomic? false
      touches_resources [Page]

      argument :display_name, :string

      validate attribute_equals(:status, :invited)
      change SetIdentity
      change set_attribute(:status, :active)
      change {Page.Changes.CreateDescription, foreign_key: :membership_id}
    end

    update :decline do
      require_atomic? false

      validate attribute_equals(:status, :invited)
      validate OwnerMustRemainMember
      change set_attribute(:status, :declined)
    end

    update :reinvite do
      require_atomic? false

      validate attribute_in(:status, [:declined, :disabled])
      change set_attribute(:status, :invited)
    end

    update :disable do
      require_atomic? false

      validate attribute_equals(:status, :active)
      validate OwnerMustRemainMember
      change set_attribute(:status, :disabled)
    end

    update :set_privileges do
      accept [:privileges]
      require_atomic? false

      change fn changeset, _context ->
        Ash.Changeset.update_change(changeset, :privileges, fn privileges ->
          privileges |> Enum.uniq() |> Enum.sort()
        end)
      end
    end
  end

  policies do
    policy action(:current_user) do
      forbid_unless actor_present()
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action(:own) do
      authorize_if actor_present()
    end

    policy action(:read) do
      forbid_unless actor_present()
      authorize_if ActiveMember
      authorize_if expr(user_id == ^actor(:id) and status != :invited)
    end

    policy action(:read) do
      authorize_if expr(status != :invited or space.owner_id == ^actor(:id))
    end

    policy action(:read) do
      authorize_if expr(status != :declined or user_id == ^actor(:id))
      authorize_if {HasPrivilege, privilege: :manage_members}
    end

    policy action(:read) do
      authorize_if expr(status != :disabled or user_id == ^actor(:id))
      authorize_if {HasPrivilege, privilege: :manage_members}
      authorize_if {HasPrivilege, privilege: :manage_privileges}
      authorize_if {HasPrivilege, privilege: :view_disabled_memberships}
    end

    policy action(:active) do
      authorize_if ActiveMember
    end

    policy action([:accept, :decline]) do
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action([:disable, :invite, :reinvite]) do
      authorize_if {HasPrivilege, privilege: :manage_members}
    end

    policy action(:set_privileges) do
      authorize_if CanSetPrivileges
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "membership"

    publish_all :update, [:space_id, :user_id]
    publish :accept, ["access", :user_id]
    publish :disable, ["access", :user_id]
    publish :accept, ["profiles", :space_id]
    publish :disable, ["profiles", :space_id]
  end

  changes do
    change optimistic_lock(:version), on: :update
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  attributes do
    uuid_v7_primary_key :id
    timestamps()

    attribute :version, :integer do
      allow_nil? false
      default 1
    end

    attribute :status, :atom do
      allow_nil? false
      constraints one_of: [:invited, :active, :declined, :disabled]
      default :invited
      public? true
    end

    attribute :display_name, :string do
      constraints min_length: 1, max_length: 80
      public? true
    end

    attribute :slug, :string do
      constraints min_length: 1, max_length: 80
      public? true
    end

    attribute :privileges, {:array, Privilege} do
      allow_nil? false
      default [:edit_own_member_page]
      public? true
    end
  end

  relationships do
    belongs_to :space, Lex.Accounts.Space do
      allow_nil? false
    end

    belongs_to :user, Lex.Accounts.User do
      allow_nil? false
      attribute_public? true
    end
  end

  calculations do
    calculate :hue, :integer, expr(user.hue)
    calculate :invited_name, :string, expr(if(status == :invited, do: user.display_name))
  end

  identities do
    identity :unique_space_user, [:user_id]

    identity :unique_space_slug, [:slug],
      eager_check?: true,
      field_names: [:display_name],
      message: "Not available"
  end

  def invite(scope, user_id) do
    __MODULE__
    |> Ash.Changeset.for_create(:invite, %{user_id: user_id}, scope: scope)
    |> Ash.create()
  end

  def subscribe(%Lex.Scope{user: %User{id: user_id}} = scope) do
    scope |> subscribe(user_id)
  end

  def subscribe(%Lex.Scope{space: %Space{id: space_id}}, user_id) do
    Phoenix.PubSub.subscribe(Lex.PubSub, "membership:#{space_id}:#{user_id}")
  end

  def subscribe_access(%Lex.Scope{user: %User{id: user_id}}) do
    Phoenix.PubSub.subscribe(Lex.PubSub, "membership:access:#{user_id}")
  end

  def subscribe_profiles(%Lex.Scope{space: %Space{id: space_id}}) do
    Phoenix.PubSub.subscribe(Lex.PubSub, "membership:profiles:#{space_id}")
  end

  def accept(scope, membership, display_name) do
    membership
    |> Ash.Changeset.for_update(:accept, %{display_name: display_name}, scope: scope)
    |> Ash.update()
  end

  def decline(scope, membership) do
    membership
    |> Ash.Changeset.for_update(:decline, %{}, scope: scope)
    |> Ash.update()
  end

  def disable(scope, membership) do
    membership
    |> Ash.Changeset.for_update(:disable, %{}, scope: scope)
    |> Ash.update()
  end

  def reinvite(scope, membership) do
    membership
    |> Ash.Changeset.for_update(:reinvite, %{}, scope: scope)
    |> Ash.update()
  end

  def set_privileges(scope, membership, privileges) do
    membership
    |> Ash.Changeset.for_update(:set_privileges, %{privileges: privileges}, scope: scope)
    |> Ash.update()
  end

  def get(%Lex.Scope{space: %Space{}} = scope) do
    __MODULE__
    |> Ash.Query.for_read(:own, %{}, scope: scope)
    |> Ash.read_one(scope: scope)
  end

  def get(%Lex.Scope{} = scope, membership_id) do
    __MODULE__ |> Ash.get(membership_id, scope: scope)
  end

  def find_active_by_user!(%Lex.Scope{} = scope, user_id) do
    __MODULE__
    |> Ash.Query.for_read(:active, %{}, scope: scope)
    |> Ash.Query.filter(user_id == ^user_id and not is_nil(display_name) and not is_nil(slug))
    |> Ash.read_one!(scope: scope)
  end

  def list(%Lex.Scope{space: %Space{}} = scope) do
    list_query() |> Ash.read(scope: scope)
  end

  def list!(%Lex.Scope{space: %Space{}} = scope) do
    list_query() |> Ash.read!(scope: scope)
  end

  def list_active!(%Lex.Scope{space: %Space{}} = scope) do
    __MODULE__
    |> Ash.Query.filter(status == :active)
    |> Ash.Query.load(:hue)
    |> Ash.read!(scope: scope)
  end

  def label(%{__struct__: __MODULE__, display_name: name}) when is_binary(name), do: name
  def label(%{__struct__: __MODULE__, invited_name: name}) when is_binary(name), do: name
  def label(%{__struct__: __MODULE__, user: %User{display_name: name}}), do: name
  def label(%{__struct__: __MODULE__}), do: "Member"

  defp list_query do
    Ash.Query.load(__MODULE__, [:hue, :invited_name])
  end

  def list_invitable_users!(%Lex.Scope{space: %Space{id: space_id}, user: %User{} = user} = scope) do
    case user |> Access.check_privilege(space_id, :manage_members) do
      {:ok, true} -> :ok
      {:ok, false} -> raise Ash.Error.Forbidden
      {:error, error} -> raise error
    end

    # Exclude existing memberships regardless of their visibility to the inviter.
    membership_user_ids =
      __MODULE__
      |> Ash.Query.select([:user_id])
      |> Ash.read!(tenant: space_id, authorize?: false)
      |> Enum.map(& &1.user_id)

    User
    |> Ash.Query.filter(id not in ^membership_user_ids)
    |> Ash.Query.sort(:display_name)
    |> Ash.read!(scope: scope)
  end
end
