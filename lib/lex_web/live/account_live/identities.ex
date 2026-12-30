defmodule LexWeb.AccountLive.Identities do
  use LexWeb, :html
  alias Lex.ProviderConfig
  alias LexWeb.Components.LoginProviders

  attr :provider, :atom, required: true
  attr :user_id, :string, required: true
  attr :identity, :map, required: true

  def render(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center justify-between gap-3 p-4">
      <div class="min-w-0">
        <div class="flex items-center gap-2">
          <span class="font-medium">{LoginProviders.label(@provider)}</span>
          <span :if={@identity} class="badge badge-sm badge-success">Linked</span>
        </div>
        <div :if={@identity} class="mt-1 break-words text-sm text-base-content/75">
          <p :if={@identity.name}>{@identity.name}</p>
          <p :if={@provider == :telegram}>Telegram ID {@identity.subject}</p>
          <p :if={@identity.email}>
            {to_string(@identity.email)}
            <span :if={!@identity.email_verified}>(unverified)</span>
          </p>
        </div>
        <p :if={!@identity} class="text-sm text-base-content/60">Not linked</p>
      </div>
      <div :if={!@identity}>
        <%= if ProviderConfig.enabled?(@provider) do %>
          <LoginProviders.button provider={@provider} link_user_id={@user_id} />
        <% else %>
          <span class="text-sm text-base-content/60">Unavailable</span>
        <% end %>
      </div>
    </div>
    """
  end
end
