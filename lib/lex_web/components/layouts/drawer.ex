defmodule LexWeb.Layouts.Drawer do
  use LexWeb, :html

  alias Lex.Scope
  alias LexWeb.Components
  alias LexWeb.Router.Path
  alias LexWeb.UI

  attr :active, :string, required: true
  attr :open?, :boolean, required: true
  attr :scope, :map, required: true
  attr :socket, :any, required: true
  slot :inner_block, required: true

  def render(assigns) do
    ~H"""
    <Components.Drawer.render
      open?={@open?}
      close_event={UI.toggle_drawer_event()}
    >
      {render_slot(@inner_block)}

      <:aside_start>
        <.aside_link
          active={@active}
          expand?={@open?}
          for="wiki"
          key="1"
          label="Wiki"
          navigate={Path.wiki_home(@scope)}
        />

        <.aside_link
          active={@active}
          expand?={@open?}
          for="topics"
          key="2"
          label="Topics"
          navigate={Path.topics(@scope)}
        />

        <.aside_link
          active={@active}
          expand?={@open?}
          for="members"
          key="3"
          label="Members"
          navigate={Path.members(@scope)}
        />

        <.aside_link
          active={@active}
          expand?={@open?}
          for="items"
          key="4"
          label="Items"
          navigate={Path.items(@scope)}
        />

        <.aside_link
          :if={Scope.space_owner?(@scope)}
          active={@active}
          expand?={@open?}
          for="admin"
          label="Admin"
          navigate={Path.admin(@scope)}
        />
      </:aside_start>

      <:aside_end>
        <.aside_link
          active={@active}
          expand?={@open?}
          for="help"
          key="h"
          label="Help"
          navigate={Path.help(@scope)}
        />
      </:aside_end>
    </Components.Drawer.render>
    """
  end

  attr :active, :string, required: true
  attr :expand?, :boolean, default: false
  attr :for, :string, required: true
  attr :key, :string, required: false
  attr :label, :string, required: true
  attr :rest, :global, include: ~w(navigate)

  defp aside_link(assigns) do
    ~H"""
    <Components.Shortcut.render key={assigns[:key]} direction="right">
      <.link
        class={[
          "h-8 rounded px-2",
          "flex items-center gap-2",
          "font-semibold text-sm",
          "transition",
          !@expand? && "aspect-square",
          !@expand? && "justify-center",
          @active != @for && "opacity-50 hover:opacity-100"
        ]}
        {@rest}
      >
        <Components.IconFor.render target={@for} />
        <span :if={@expand?}>{@label}</span>
      </.link>
    </Components.Shortcut.render>
    """
  end
end
