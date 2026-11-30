defmodule Lex.Accounts.User do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshAuthentication, AshAuthenticationDevUsers.Strategy]

  authentication do
    strategies do
      dev_users do
        identity(:unique_display_name)

        users(
          tom: %{display_name: "Tom", hue: 25},
          sandra: %{display_name: "Sandra", hue: 115},
          john: %{display_name: "John", hue: 205},
          alice: %{display_name: "Alice", hue: 295}
        )
      end
    end

    add_ons do
      log_out_everywhere do
        apply_on_password_change? true
      end
    end

    tokens do
      enabled? true
      token_resource Lex.Accounts.Token
      signing_secret Lex.Secrets
      store_all_tokens? true
      require_token_presence_for_authentication? true
    end
  end

  postgres do
    table "users"
    repo Lex.Repo
  end

  actions do
    defaults [:read]

    read :get_by_subject do
      description "Get a user by the subject claim in a JWT"
      argument :subject, :string, allow_nil?: false
      get? true
      prepare AshAuthentication.Preparations.FilterBySubject
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    policy action_type(:read) do
      authorize_if actor_present()
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :display_name, :string do
      allow_nil? false
      public? true
    end

    attribute :hue, :integer do
      allow_nil? false
      constraints min: 0, max: 359
      public? true
    end
  end

  relationships do
    has_many :memberships, Lex.Accounts.Membership do
      destination_attribute :user_id
      read_action :current_user
    end
  end

  identities do
    identity :unique_display_name, [:display_name]
  end
end
