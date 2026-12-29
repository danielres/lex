defmodule Lex.Access.Source do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Access,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @available_roles [:member, :administrator]

  postgres do
    table "access_sources"
    repo Lex.Repo
  end

  actions do
    defaults [:read, create: :*, update: :*]
  end

  policies do
    policy always() do
      forbid_if always()
    end
  end

  attributes do
    uuid_v7_primary_key :id
    timestamps()
    attribute :last_update_date, :integer, public?: true
    attribute :last_update_id, :integer, public?: true
    attribute :provider, :atom, public?: true, allow_nil?: false
    attribute :subject, :string, public?: true, allow_nil?: false
    attribute :title, :string, public?: true, allow_nil?: false
    attribute :claimed_by_user_id, :uuid, public?: true, allow_nil?: true
    attribute :claimed_at, :utc_datetime_usec, public?: true, allow_nil?: true

    attribute :bot_role, :atom do
      public? true
      allow_nil? false
      constraints one_of: [:member, :administrator, :unavailable]
    end
  end

  relationships do
    has_many :grants, Lex.Access.Grant, destination_attribute: :source_id
    has_many :connections, Lex.Access.SpaceSource, destination_attribute: :source_id
  end

  calculations do
    calculate :available, :boolean, expr(bot_role in ^@available_roles)
  end

  identities do
    identity :unique_source, [:provider, :subject]
  end

  def available?(source), do: source.bot_role in @available_roles
end
