defmodule LexWeb.SpaceLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias LexWeb.Components.Avatar
  alias LexWeb.Router.Path
  alias LexWeb.UI
  alias Utils.Time

  delegate(:ui, UI)

  def mount(params, session, socket) do
    scope = socket.assigns.scope

    space =
      scope.space
      |> Ash.load!(
        [:active_memberships_count, :pages_count, :topics_count, owner_membership: :hue],
        scope: scope
      )

    socket =
      socket
      |> delegate_mount(params, session)
      |> assign(:space, space)

    {:ok, socket}
  end

  def render(assigns) do
    ~H"""
    <Layouts.app
      active="space"
      flash={@flash}
      scope={@scope}
      socket={@socket}
      ui={@ui}
    >
      <:page_head>
        <Layouts.page_head>
          <:crumb><.link navigate={Path.spaces()} class="clickable">Spaces</.link></:crumb>
          <:title>{@space.name}</:title>
        </Layouts.page_head>
      </:page_head>

      <div class={["autogrid gap-4"]}>
        <.cell>
          <:title>Wiki pages</:title>
          <:count>{@space.pages_count}</:count>
        </.cell>

        <.cell>
          <:title>Members</:title>
          <:count>{@space.active_memberships_count}</:count>
        </.cell>

        <.cell>
          <:title>Topics</:title>
          <:count>{@space.topics_count}</:count>
        </.cell>

        <.cell>
          <:title>Created</:title>
          <:count>{@space.inserted_at |> Time.relative()}</:count>
        </.cell>

        <.cell>
          <:title>By</:title>
          <:custom>
            <.link
              :if={@space.owner_membership}
              class="clickable text-sm font-bold flex gap-2 items-center"
              navigate={Path.to(@scope, @space.owner_membership)}
            >
              {@space.owner_membership.display_name}
              <Avatar.render for={@space.owner_membership} />
            </.link>
          </:custom>
        </.cell>
      </div>
    </Layouts.app>
    """
  end

  defp cell(assigns) do
    ~H"""
    <div class={[
      "rounded border border-base-content/10 bg-card px-4 py-4",
      "flex"
    ]}>
      <h3 class="small-caps flex">{render_slot(@title)}</h3>
      <div class="ml-auto">
        <span :if={assigns[:count]} class="badge bg-base-300 font-bold">{render_slot(@count)}</span>
        <div :if={assigns[:custom]}>{render_slot(@custom)}</div>
      </div>
    </div>
    """
  end
end
