defmodule Lex.Accounts.ExternalIdentity do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "external_identities"
    repo Lex.Repo
  end

  actions do
    defaults [:read, create: :*, update: :*]
  end

  policies do
    policy action_type(:read) do
      authorize_if relates_to_actor_via(:user)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :provider, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:google, :telegram]]

    attribute :subject, :string, allow_nil?: false, public?: true
    attribute :email, :ci_string, public?: true
    attribute :name, :string, public?: true
    attribute :avatar_url, :string, public?: true
    attribute :email_verified, :boolean, default: false, public?: true
    attribute :last_authenticated_at, :utc_datetime_usec, public?: true
    attribute :last_telegram_timestamp, :integer, public?: true
  end

  relationships do
    belongs_to :user, Lex.Accounts.User, allow_nil?: false, attribute_public?: true
  end

  identities do
    identity :provider_subject, [:provider, :subject]
    identity :user_provider, [:user_id, :provider]
  end
end
