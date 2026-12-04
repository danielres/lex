defmodule LexWeb.Live.PageEditor.Revisions.ButtonToggle do
  use LexWeb, :html
  use LiveDelegate, path: [:revisions]

  alias LexWeb.Layouts

  def render(assigns) do
    ~H"""
    <Layouts.action_button
      title={(@active? && "Close") || "View versions"}
      icon="hero-clock-solid"
      active?={@active?}
      data-testid="revisions-toggle"
      phx-click={delegate_event("toggle")}
    />
    """
  end
end
