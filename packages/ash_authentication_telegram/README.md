# AshAuthenticationTelegram

Add this directory as a local Mix dependency and add
`AshAuthenticationTelegram.Strategy` to the User resource's extensions
alongside `AshAuthentication`. Enable tokens and configure the strategy.

```elixir
authentication do
  strategies do
    telegram do
      bot_token "TELEGRAM_BOT_TOKEN"
      resolver MyApp.Accounts.Identities
    end
  end
end
```

The token option names an environment variable. The strategy accepts Telegram
Login Widget fields as strings and verifies signed responses up to five minutes
old through Assent. It invokes
`resolver.resolve(:telegram, claims, actor, verified_timestamp)`.
Resolve by the stable subject, atomically reject reused or older timestamps,
and return `{:ok, user}` or `{:error, reason}`. A supplied actor is an explicit
linking request. Reject subjects owned by anyone else.

Lexical calls the strategy's sign-in action from its own CSRF-protected POST
callback after checking session state. Use a single callback entry point.
The package does not configure bot webhooks, discover groups or authorize
access to spaces.
