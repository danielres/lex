defmodule LexWeb.SignInLive do
  use LexWeb, :live_view
  alias Lex.ProviderConfig
  alias LexWeb.Components.LoginProviders

  @impl true
  def mount(%{"state" => _}, _, socket) do
    {:ok, assign(socket, :telegram_callback?, true)}
  end

  def mount(_, _, socket) do
    if socket.assigns.current_user do
      {:ok, redirect(socket, to: ~p"/account")}
    else
      providers = Enum.filter([:google, :telegram], &ProviderConfig.enabled?/1)

      {:ok,
       assign(socket,
         telegram_callback?: false,
         providers: providers,
         dev?: AshAuthenticationDevUsers.enabled?()
       )}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.flash_group flash={@flash} />
    <main class="mx-auto max-w-sm space-y-4 py-20">
      <%= if @telegram_callback? do %>
        <div
          class="flex items-center justify-center gap-3"
          role="status"
          data-testid="telegram-callback"
        >
          <span class="loading loading-spinner loading-sm" aria-hidden="true"></span>
          {if @current_user, do: "Linking your Telegram account…", else: "Signing you in…"}
        </div>
      <% else %>
        <h1 class="text-xl font-semibold">Sign in</h1>
        <LoginProviders.button :for={provider <- @providers} provider={provider} />
        <p :if={@providers == [] and !@dev?}>Sign-in is currently unavailable.</p>
        <.link :if={@dev?} href="/dev/auth/sign-in" class="link">Development users</.link>
      <% end %>
    </main>
    """
  end
end
