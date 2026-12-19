defmodule LexWeb.SpaceLive.Stats do
  use LexWeb, :live_view
  use LiveDelegate, path: [:stats]

  alias LexWeb.Components.Avatar
  alias LexWeb.Router.Path
  alias Utils.Time

  def on_mount(_params, _session, socket) do
    scope = socket.assigns.scope

    space =
      scope.space
      |> Ash.load!(
        [
          :active_memberships_count,
          :pages_count,
          :topics_count,
          :items_count,
          owner_membership: :hue
        ],
        scope: scope
      )

    socket |> delegate_assign(%{space: space})
  end

  attr :stats, :map, required: true
  attr :scope, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <.cell to={Path.wiki(@scope)}>
      <:title>Wiki pages</:title>
      <:count>{@stats.space.pages_count}</:count>
    </.cell>

    <.cell to={Path.topics(@scope)}>
      <:title>Topics</:title>
      <:count>{@stats.space.topics_count}</:count>
    </.cell>

    <.cell to={Path.items(@scope)}>
      <:title>Items</:title>
      <:count>{@stats.space.items_count}</:count>
    </.cell>

    <.cell to={Path.members(@scope)}>
      <:title>Members</:title>
      <:count>{@stats.space.active_memberships_count}</:count>
    </.cell>

    <.cell>
      <:title>Created</:title>
      <:count>{@stats.space.inserted_at |> Time.relative()}</:count>
    </.cell>

    <.cell
      :if={@stats.space.owner_membership}
      to={Path.to(@scope, @stats.space.owner_membership)}
    >
      <:title>Owner</:title>
      <:custom>
        <span class="text-sm font-bold flex gap-2 items-center">
          <%!-- {@stats.space.owner_membership.display_name} --%>
          <Avatar.render for={@stats.space.owner_membership} />
        </span>
      </:custom>
    </.cell>
    """
  end

  attr :to, :string, default: nil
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
        <.cell_content {assigns} />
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
