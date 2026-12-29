defmodule LexWeb.Router.ReservedSlugs do
  @moduledoc "Top-level routes that cannot be used as space slugs."

  @slugs ~w(account sign-in)

  def reserved?(slug), do: slug in @slugs
end
