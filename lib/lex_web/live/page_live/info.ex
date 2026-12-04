defmodule LexWeb.PageLive.Info do
  use LexWeb, :live_view
  use LiveDelegate, path: [:info]

  alias Lex.Accounts.Membership
  alias LexWeb.Components.ResourceInfo
  alias LexWeb.Layouts
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.Rename
  alias LexWeb.Router.Path

  @impl true
  def handle_event("toggle", _, socket) do
    live_action =
      case socket.assigns.live_action do
        :info -> :show
        _ -> :info
      end

    socket =
      socket
      |> PageEditor.transition(fn socket ->
        %{scope: scope, host: page} = socket.assigns

        author =
          if live_action == :info, do: Membership.find_active_by_user!(scope, page.author_id)

        socket
        |> Rename.clear()
        |> assign(:live_action, live_action)
        |> delegate_assign(%{author: author})
      end)

    {:noreply, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <ResourceInfo.container>
      <ResourceInfo.path_preview path={Path.to(@scope, @page)} />

      <hr class="text-base-content/20 my-2" />

      <ResourceInfo.created_by
        author={@info.author}
        scope={@scope}
        data-testid="page-author"
        inserted_at={@page.inserted_at}
      />
    </ResourceInfo.container>
    """
  end

  attr :active?, :boolean, required: true

  def button_toggle(assigns) do
    ~H"""
    <Layouts.action_button
      title="Page info"
      active?={@active?}
      icon="hero-information-circle-micro"
      data-testid="page-info-toggle"
      phx-click={delegate_event("toggle")}
    />
    """
  end
end
