defmodule LexWeb.Layouts.Drawer do
  use LexWeb, :html

  alias LexWeb.Components
  alias Lex.Scope
  alias LexWeb.Components.Shortcut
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
          active?={@active == "wiki"}
          expand?={@open?}
          icon="hero-book-open-mini"
          key="1"
          label="Wiki"
          navigate={Path.wiki_home(@scope)}
        />

        <.aside_link
          active?={@active == "topics"}
          expand?={@open?}
          icon="hero-tag-mini"
          key="2"
          label="Topics"
          navigate={Path.topics(@scope)}
        />

        <.aside_link
          active?={@active == "members"}
          expand?={@open?}
          icon="hero-user-group-mini"
          key="3"
          label="Members"
          navigate={Path.members(@scope)}
        />

        <.aside_link
          active?={@active == "items"}
          expand?={@open?}
          icon="hero-paper-clip-micro"
          key="4"
          label="Items"
          navigate={Path.items(@scope)}
        />

        <.aside_link
          :if={Scope.space_owner?(@scope)}
          active?={@active == "admin"}
          expand?={@open?}
          icon="hero-adjustments-horizontal-mini"
          label="Admin"
          navigate={Path.admin(@scope)}
        />
      </:aside_start>

      <:aside_end>
        <.aside_link
          active?={@active == "help"}
          expand?={@open?}
          icon="hero-question-mark-circle-mini"
          key="h"
          label="Help"
          navigate={Path.help(@scope)}
        />
      </:aside_end>
    </Components.Drawer.render>
    """
  end

  attr :active?, :boolean, default: false
  attr :expand?, :boolean, default: false
  attr :icon, :string, required: true
  attr :key, :string, required: false
  attr :label, :string, required: true
  attr :rest, :global, include: ~w(navigate)

  defp aside_link(assigns) do
    ~H"""
    <Shortcut.render key={assigns[:key]} direction="right">
      <.link
        class={[
          "h-8 rounded px-2",
          "flex items-center gap-2",
          "font-semibold text-sm",
          "transition",
          !@expand? && "aspect-square",
          !@expand? && "justify-center",
          !@active? && "opacity-50 hover:opacity-100"
        ]}
        {@rest}
      >
        <.icon name={@icon} />
        <span :if={@expand?}>{@label}</span>
      </.link>
    </Shortcut.render>
    """
  end
end
