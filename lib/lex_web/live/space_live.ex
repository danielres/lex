defmodule LexWeb.SpaceLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias LexWeb.Components.Avatar
  alias LexWeb.Components.Shortcut
  alias LexWeb.Router.Path
  alias LexWeb.SpaceLive.Updates
  alias LexWeb.UI
  alias Utils.Time

  delegate(:ui, UI)
  delegate(:updates, Updates)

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

      <main class="space-y-4">
        <section class={["autogrid gap-4"]}>
          <.stats scope={@scope} space={@space} />
        </section>

        <section>
          <Updates.render />
        </section>
      </main>
    </Layouts.app>
    """
  end

  def stats(assigns) do
    ~H"""
    <.cell to={Path.wiki(@scope)} key="1">
      <:title>Wiki pages</:title>
      <:count>{@space.pages_count}</:count>
    </.cell>

    <.cell to={Path.topics(@scope)} key="2">
      <:title>Topics</:title>
      <:count>{@space.topics_count}</:count>
    </.cell>

    <.cell to={Path.members(@scope)} key="3">
      <:title>Members</:title>
      <:count>{@space.active_memberships_count}</:count>
    </.cell>

    <.cell>
      <:title>Created</:title>
      <:count>{@space.inserted_at |> Time.relative()}</:count>
    </.cell>

    <.cell to={Path.to(@scope, @space.owner_membership)}>
      <:title>By</:title>
      <:custom>
        <span class="text-sm font-bold flex gap-2">
          {@space.owner_membership.display_name}
          <Avatar.render for={@space.owner_membership} />
        </span>
      </:custom>
    </.cell>
    """
  end

  attr :to, :string, default: nil
  attr :key, :string, default: nil
  slot :count, required: false
  slot :custom, required: false
  slot :title, required: true

  defp cell(assigns) do
    ~H"""
    <div class={["rounded border border-base-content/10 bg-card"]}>
      <.link
        :if={assigns[:to]}
        navigate={@to}
        class="p-4 block clickable"
      >
        <Shortcut.render
          class="w-full"
          direction="bottom"
          key={@key}
        >
          <.cell_content {assigns} />
        </Shortcut.render>
      </.link>

      <div
        :if={!assigns[:to]}
        class="p-4 opacity-80"
      >
        <.cell_content {assigns} />
      </div>
    </div>
    """
  end

  defp cell_content(assigns) do
    ~H"""
    <div class="flex">
      <h3 class="small-caps flex">{render_slot(@title)}</h3>
      <div class="ml-auto">
        <span :if={assigns[:count] != []} class="badge bg-base-300 font-bold">{render_slot(@count)}</span>
        <div :if={assigns[:custom] != []}>{render_slot(@custom)}</div>
      </div>
    </div>
    """
  end
end
