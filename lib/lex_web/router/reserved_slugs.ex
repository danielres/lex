defmodule LexWeb.Router.ReservedSlugs do
  @moduledoc "Top-level routes that cannot be used as space slugs."

  @slugs ~w(account ash-typescript sign-in sign-out)

  def reserved?(slug), do: slug in @slugs
end
