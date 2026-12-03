[
  import_deps: [
    :ash_authentication,
    :ash_authentication_dev_users,
    :ash_authentication_phoenix,
    :ash_typescript,
    :ash_admin,
    :ash_postgres,
    :ash_paper_trail,
    :ash_phoenix,
    :ash,
    :reactor,
    :ecto,
    :ecto_sql,
    :phoenix
  ],
  subdirectories: ["packages/*", "priv/*/migrations"],
  plugins: [Spark.Formatter, Phoenix.LiveView.HTMLFormatter],
  inputs: ["*.{heex,ex,exs}", "{config,lib,test}/**/*.{heex,ex,exs}", "priv/*/seeds.exs"]
]
