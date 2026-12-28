defmodule LexWeb.AccountLive.Spaces do
  use LexWeb, :html
  alias LexWeb.Router.Path

  attr :entry, :map, required: true

  def render(assigns) do
    ~H"""
    <.link
      navigate={Path.to(@entry.space)}
      class="flex items-center justify-between gap-3 p-4 group"
    >
      <div class="min-w-0 break-words">
        <p class="font-medium">
          {@entry.space.name}
          <span :if={@entry.owner?} class="badge badge-sm badge-info">Owner</span>
        </p>
        <p :if={@entry.onboarding?} class="text-sm">Choose a display name to join</p>
        <p :if={!@entry.onboarding?} class="text-sm opacity-70">
          Member as <span class="font-semibold">{@entry.display_name}</span>
        </p>
        <ul class="mt-1 text-sm text-base-content/70">
          <li :for={grant <- @entry.direct}>{reason(grant)}</li>
          <li :for={group <- @entry.groups}>Telegram · {group}</li>
        </ul>
      </div>
      <.icon name="hero-chevron-right-micro" class="opacity-60 group-hover:opacity-100 transition" />
    </.link>
    """
  end

  defp reason(:manual), do: "Access granted directly"
  defp reason({:google, email}), do: "Google · Whitelisted email · #{email}"
end
