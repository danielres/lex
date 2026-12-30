defmodule Lex.MixProject do
  use Mix.Project

  def project do
    [
      app: :lex,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader],
      consolidate_protocols: Mix.env() != :dev
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Lex.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:jsv, "~> 0.28.3"},
      {:ash_paper_trail, "~> 0.8.1"},
      {:mix_test_interactive, "~> 6.0", only: :dev, runtime: false},
      {:ash_authentication_dev_users, path: "packages/ash_authentication_dev_users"},
      {:ash_authentication_telegram, path: "packages/ash_authentication_telegram"},
      # TODO: upgrade assent when possible
      # ash_authentication requires assent < 0.3.0 
      # https://hex.pm/packages/ash_authentication/4.15.4/dependencies
      # the assent vulnerability concerns Apple authentication, which Lex doesn't use.
      # see output from: `mix hex.audit`
      {:assent, "~> 0.2.13"},
      {:picosat_elixir, "~> 0.2"},
      {:ash_authentication_phoenix, "~> 2.0"},
      {:ash_authentication, "~> 4.15"},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:group, "~> 0.3.1"},
      {:toast, "~> 0.3.1"},
      {:tzdata, "~> 1.1"},
      {:y_ex, "~> 0.13.0"},
      {:live_delegate, "~> 0.2.0"},
      {:sourceror, "~> 1.8", only: [:dev, :test]},
      {:ash_typescript, "~> 0.19"},
      {:usage_rules, "~> 1.0", only: [:dev]},
      {:live_debugger, "~> 1.0", only: [:dev]},
      {:ash_admin, "~> 1.0"},
      {:ash_postgres, "~> 2.0"},
      {:ash_phoenix, "~> 2.0"},
      {:ash, "~> 3.0"},
      {:igniter, "~> 0.6", only: [:dev, :test]},
      {:phoenix, "~> 1.8.15"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, ">= 0.0.0"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.0"},
      {:lazy_html, ">= 0.1.0", only: :test},
      # {:phoenix_live_dashboard, "~> 0.8.3"},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      {:heroicons,
       github: "tailwindlabs/heroicons",
       tag: "v2.2.0",
       sparse: "optimized",
       app: false,
       compile: false,
       depth: 1},
      {:daisyui,
       github: "saadeghi/daisyui",
       tag: "v5.8.3",
       sparse: "packages/bundle",
       app: false,
       compile: false,
       depth: 1},
      {:swoosh, "~> 1.16"},
      {:req, "~> 0.5"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:gettext, "~> 1.0"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.2.0"},
      {:bandit, "~> 1.5"}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ash.setup", "assets.setup", "assets.build", "run priv/repo/seeds.exs"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ash.setup --quiet", "test"],
      "assets.setup": [
        "tailwind.install --if-missing",
        "esbuild.install --if-missing",
        "ash_typescript.npm_install",
        "cmd --cd assets npm run copy:static-assets"
      ],
      "assets.build": [
        "compile",
        "cmd --cd assets npm run copy:static-assets",
        "tailwind lex",
        "esbuild lex"
      ],
      "assets.deploy": [
        "cmd --cd assets npm run copy:static-assets",
        "tailwind lex --minify",
        "esbuild lex --minify",
        "phx.digest"
      ],
      precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"],
      "ash.setup": ["ash.setup", "run priv/repo/seeds.exs"]
    ]
  end
end
