defmodule LexWeb.SignInLive do
  use LexWeb, :live_view
  alias LexWeb.Components.LoginProviders

  @impl true
  def mount(params, _, socket) do
    # The Telegram callback script needs this page to process the signed fragment.
    if socket.assigns.current_user && !Map.has_key?(params, "state") do
      {:ok, redirect(socket, to: ~p"/account")}
    else
      providers = Enum.filter([:google, :telegram], &LexWeb.ProviderConfig.enabled?/1)
      {:ok, assign(socket, providers: providers, dev?: AshAuthenticationDevUsers.enabled?())}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main class="mx-auto max-w-sm space-y-4 py-20">
      <.link :if={@current_user} navigate={~p"/account"} class="link">Back to account</.link>
      <div :if={!@current_user} class="space-y-4">
        <h1 class="text-xl font-semibold">Sign in</h1>
        <LoginProviders.button :for={provider <- @providers} provider={provider} />
        <p :if={@providers == [] and !@dev?}>Sign-in is currently unavailable.</p>
        <.link :if={@dev?} href="/dev/auth/sign-in" class="link">Development users</.link>
      </div>
    </main>
    """
  end
end
