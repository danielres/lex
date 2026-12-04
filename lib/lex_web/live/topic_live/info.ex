defmodule LexWeb.TopicLive.Info do
  use LexWeb, :live_view
  use LiveDelegate, path: [:info]

  alias Lex.Accounts.Membership
  alias LexWeb.Components.ResourceInfo
  alias LexWeb.Layouts
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.Rename
  alias LexWeb.Router.Path
  alias LexWeb.TopicLive

  @impl true
  def handle_event("toggle", _, socket) do
    live_action =
      case socket.assigns.live_action do
        action when action in [:info, :rename] -> :show
        _ -> :info
      end

    %{scope: scope, topic: topic} = socket.assigns

    author =
      if live_action == :info do
        Membership.find_active_by_user!(scope, topic.author_id)
      end

    socket =
      socket
      |> PageEditor.transition(fn socket ->
        socket
        |> Rename.clear()
        |> assign(:live_action, live_action)
        |> delegate_assign(%{author: author})
        |> TopicLive.sync_slug()
      end)

    {:noreply, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <ResourceInfo.container>
      <ResourceInfo.path_preview path={Path.to(@scope, @topic)} />

      <hr class="text-base-content/20 my-2" />

      <ResourceInfo.created_by
        author={@info.author}
        scope={@scope}
        inserted_at={@topic.inserted_at}
        data-testid="topic-author"
      />
    </ResourceInfo.container>
    """
  end

  attr :active?, :boolean, required: true

  def button_toggle(assigns) do
    ~H"""
    <Layouts.action_button
      active?={@active?}
      title="Topic info"
      data-testid="topic-info-toggle"
      phx-click={delegate_event("toggle")}
      icon="hero-information-circle-micro"
    />
    """
  end
end
