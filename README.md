# Lex

## Architecture

1. [Authentication and space access](auth.md) follows sign-in, identity linking,
   onboarding and access changes through the code.
2. [Scaling Lex](scaling.md) covers Telegram throughput, database locks,
   deployment assumptions and what to measure next.

## Local development

See [Telegram setup](telegram.md) for sign-in, group access and local tunnels.

To start your Phoenix server:

* Run `mix setup` to install and setup dependencies
* Start Phoenix endpoint with `mix phx.server` or inside IEx with `iex -S mix phx.server`

Now you can visit [`localhost:4000`](http://localhost:4000) from your browser.

Ready to run in production? Please [check our deployment guides](https://phoenix.hexdocs.pm/deployment.html).

## Learn more

* Official website: https://www.phoenixframework.org/
* Guides: https://phoenix.hexdocs.pm/overview.html
* Docs: https://phoenix.hexdocs.pm
* Forum: https://elixirforum.com/c/phoenix-forum
* Source: https://github.com/phoenixframework/phoenix
