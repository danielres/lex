defmodule Lex.Accounts.User do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [
      AshAuthentication,
      AshAuthenticationDevUsers.Strategy,
      AshAuthenticationTelegram.Strategy
    ]

  authentication do
    strategies do
      telegram do
        bot_token("TELEGRAM_BOT_TOKEN")
        resolver(Lex.Accounts.Identities)
      end

      dev_users do
        identity(:unique_dev_key)

        users(
          tom: %{dev_key: "Tom"},
          sandra: %{dev_key: "Sandra"},
          john: %{dev_key: "John"},
          alice: %{dev_key: "Alice"}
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

    create :register do
      accept []
    end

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
      authorize_if expr(id == ^actor(:id))
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :dev_key, :string
  end

  relationships do
    has_many :memberships, Lex.Accounts.Membership do
      destination_attribute :user_id
      read_action :current_user
    end
  end

  identities do
    identity :unique_dev_key, [:dev_key]
  end
end
