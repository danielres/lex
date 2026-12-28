defmodule LexWeb.AccountLive do
  use LexWeb, :live_view

  alias Lex.Access.Account
  alias LexWeb.AccountLive.Identities
  alias LexWeb.Router.Path

  @impl true
  def mount(_, _, socket) do
    scope = socket.assigns.scope

    {:ok, assign(socket, :identities, Account.identities(scope))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main class="mx-auto max-w-2xl space-y-8 px-4 py-8 sm:py-12">
      <header>
        <.link navigate={Path.spaces()} class="inline-flex items-center gap-1 text-sm clickable group">
          <.icon name="hero-arrow-left-micro" class="opacity-60 group-hover:opacity-100 transition" />
          Spaces
        </.link>
        <h1 class="mt-4 text-lg">Account</h1>
      </header>

      <section aria-labelledby="linked-accounts">
        <h2 id="linked-accounts" class="small-caps">Linked accounts</h2>
        <div class="mt-3 divide-y divide-base-300 rounded-lg bg-card">
          <Identities.render
            :for={provider <- [:google, :telegram]}
            provider={provider}
            identity={@identities[provider]}
          />
        </div>
      </section>
    </main>
    <Layouts.flash_group flash={@flash} />
    """
  end
end
