defmodule LexWeb.Layouts.Navbar do
  use LexWeb, :html

  alias LexWeb.Components.Avatar
  alias LexWeb.Components.Dropdown
  alias LexWeb.Components.Shortcut
  alias LexWeb.Layouts.ThemeToggle
  alias LexWeb.PresencesLive
  alias LexWeb.Router.Path
  alias LexWeb.UI

  attr :drawer_open?, :boolean, required: true
  attr :scope, :map, required: true
  attr :socket, :map, required: true

  def render(assigns) do
    ~H"""
    <div class={[
      "navbar-container",
      "bg-base-300",
      "flex items-center gap-3",
      "border-b border-base-content/20"
    ]}>
      <.toggle_button {assigns} />

      <div class="grow">
        <Shortcut.render key="0" direction="right">
          <.link navigate={Path.to(@scope.space)} class="clickable">
            {@scope.space.name}
          </.link>
        </Shortcut.render>
      </div>

      {live_render(@socket, PresencesLive,
        container: {:div, data: [testid: "presences-live"]},
        id: "app-presences-#{@scope.space.id}",
        session: %{"scope" => @scope},
        sticky: true
      )}
      <Dropdown.render id="navbar-user-dropdown" content_class="overflow-visible">
        <Shortcut.render key="8" direction="left">
          <Avatar.render
            class="clickable"
            for={%{@scope.membership | user: @scope.user}}
          />
        </Shortcut.render>

        <:content>
          <Dropdown.wrapper class="w-36 mr-6 mt-5">
            <h3 class="small-caps font-semibold">
              {@scope.membership.display_name}
            </h3>

            <div class="grid gap-1">
              <% list_item_class = "btn btn-sm flex justify-between btn-ghost hover:btn-info" %>

              <Shortcut.render key="9" direction="left">
                <.link
                  navigate={Path.to(@scope, @scope.membership)}
                  class={list_item_class}
                >
                  Profile <.icon name="hero-user-micro" />
                </.link>
              </Shortcut.render>

              <.button_sign_out class={list_item_class} />
            </div>

            <hr class={["border-base-content/20", "my-2"]} />

            <.link navigate={Path.account()} class={list_item_class}>
              Account <.icon name="hero-identification-micro" />
            </.link>

            <hr class={["border-base-content/20", "my-2"]} />

            <ThemeToggle.render />
          </Dropdown.wrapper>
        </:content>
      </Dropdown.render>
    </div>
    """
  end

  attr :class, :string, default: ""

  def button_sign_out(assigns) do
    ~H"""
    <.form for={%{}} action={Path.sign_out()} method="delete" class="contents">
      <button type="submit" class={@class}>
        Sign out <.icon name="hero-chevron-right-micro" />
      </button>
    </.form>
    """
  end

  attr :drawer_open?, :boolean, required: true

  def toggle_button(assigns) do
    ~H"""
    <div class={[
      @drawer_open? && "max-sm:hidden"
    ]}>
      <button
        data-testid="drawer-toggle"
        id="drawer-toggle"
        type="button"
        phx-click={UI.toggle_drawer_event()}
        aria-label="open sidebar"
        class={[
          "stacked",
          "cursor-pointer",
          "size-8 rounded",
          "flex items-center justify-center",
          "group"
        ]}
      >
        <.icon
          name="hero-bars-3-micro"
          class={[
            "size-5",
            !@drawer_open? && "opacity-70 group-hover:opacity-100 transition",
            @drawer_open? && "opacity-0",
            "transition"
          ]}
        />
        <.icon
          name="hero-x-mark-micro"
          class={[
            "size-5",
            @drawer_open? && "opacity-100",
            !@drawer_open? && "opacity-0",
            "transition"
          ]}
        />
      </button>
    </div>
    """
  end
end
