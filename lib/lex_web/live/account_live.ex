defmodule LexWeb.AccountLive do
  use LexWeb, :live_view

  alias Lex.Access.Account
  alias Lex.Access.Reconciliation
  alias Lex.Accounts.Membership
  alias LexWeb.AccountLive.Identities
  alias LexWeb.AccountLive.Spaces
  alias LexWeb.Router.Path

  @impl true
  def mount(_, _, socket) do
    scope = socket.assigns.scope

    if connected?(socket) do
      Membership.subscribe_access(scope)
      Reconciliation.subscribe(scope)
    end

    socket =
      socket
      |> assign(:identities, Account.identities(scope))
      |> reload_spaces()

    {:ok, socket}
  end

  @impl true
  def handle_info(%Ash.Notifier.Notification{resource: Membership}, socket),
    do: {:noreply, reload_spaces(socket)}

  def handle_info({Reconciliation, :changed}, socket), do: {:noreply, reload_spaces(socket)}

  defp reload_spaces(socket), do: assign(socket, :spaces, Account.spaces(socket.assigns.scope))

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

      <section aria-labelledby="account-spaces">
        <h2 id="account-spaces" class="small-caps">Your spaces</h2>
        <p :if={@spaces == []} class="mt-2 text-sm text-base-content/70">You have no spaces yet.</p>
        <div
          :if={@spaces != []}
          class="mt-3 divide-y divide-base-300 rounded-lg bg-card"
        >
          <Spaces.render :for={entry <- @spaces} entry={entry} />
        </div>
      </section>
    </main>
    <Layouts.flash_group flash={@flash} />
    """
  end
end
