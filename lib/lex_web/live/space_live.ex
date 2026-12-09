defmodule LexWeb.SpaceLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias LexWeb.Router.Path
  alias LexWeb.SpaceLive.Stats
  alias LexWeb.SpaceLive.Updates
  alias LexWeb.UI

  delegate(:stats, Stats)
  delegate(:ui, UI)
  delegate(:updates, Updates)

  def mount(params, session, socket) do
    socket = socket |> delegate_mount(params, session)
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
          <:title>{@scope.space.name}</:title>
        </Layouts.page_head>
      </:page_head>

      <main class="space-y-8">
        <section class={["autogrid gap-3 sm:gap-3 [--autogrid-min:10rem]"]}>
          <Stats.render stats={@stats} scope={@scope} />
        </section>

        <section class="space-y-2">
          <h2 class="small-caps">Recent updates</h2>
          <div class={[
            "text-sm",
            "border-l-2 border-base-content/20 pl-4",
            "max-h-64 overflow-y-auto"
          ]}>
            <Updates.render updates={@updates} scope={@scope} />
          </div>
        </section>
      </main>
    </Layouts.app>
    """
  end
end
