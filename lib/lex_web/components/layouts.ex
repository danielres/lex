defmodule LexWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use LexWeb, :html

  alias __MODULE__, as: This
  alias LexWeb.Components.Shortcut

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """

  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :active, :string, default: ""
  attr :scope, :map, required: true
  attr :socket, :any, required: true
  attr :ui, :map, required: true

  slot :inner_block, required: true
  slot :page_head, required: false
  slot :page_extras, required: false

  def app(assigns) do
    ~H"""
    <div
      id="app-layout-outer-shell"
      class="h-[min(100svh,var(--visual-viewport-height,100svh))] grid grid-cols-1 grid-rows-[auto_minmax(0,1fr)]"
      phx-hook="VisualViewportHeight"
    >
      <div class={[
        @ui.drawer_open? && "max-sm:opacity-0"
      ]}>
        <This.Navbar.render
          drawer_open?={@ui.drawer_open?}
          scope={@scope}
          socket={@socket}
        />
      </div>

      <This.Drawer.render
        active={@active}
        open?={@ui.drawer_open?}
        scope={@scope}
        socket={@socket}
      >
        {render_slot(@page_head)}

        <div class={[
          "min-h-0 flex-1 overflow-y-auto overscroll-y-contain"
        ]}>
          <div
            id="layout_app_page_extras"
            phx-hook="AutoAnimate"
            class="relative"
          >
            <div :if={@page_extras != []}>
              {render_slot(@page_extras)}
            </div>
          </div>
          <div class={[
            "container",
            "py-4"
          ]}>
            {render_slot(@inner_block)}
          </div>
        </div>
      </This.Drawer.render>
    </div>

    <Toast.toast_group flash={@flash} connection_toasts={true} theme="system" rich_colors={false} />
    """
  end

  attr :collapse?, :boolean, default: false
  attr :dialog?, :boolean, default: false
  attr :toolbar?, :boolean, default: false
  attr :close_event, :string, required: false
  attr :done_event, :string, default: nil

  slot :actions, required: false
  slot :dialog, required: false
  slot :toolbar, required: false
  slot :title, required: true
  slot :crumb, required: false

  def page_head(assigns) do
    ~H"""
    <button
      :if={assigns[:close_event]}
      class={[
        @dialog? && "bg-base-200/30 hover:bg-base-200/10 transition",
        @dialog? && "cursor-pointer",
        @dialog? && "fixed inset-0 z-20"
      ]}
      phx-click={@close_event}
      type="button"
    />

    <div
      class={[
        !@collapse? && "bg-base-200",
        @collapse? && "bg-base-300"
      ]}
      id="page_head_crumbs"
      phx-hook="AutoAnimate"
    >
      <div
        :if={!@collapse? && !@dialog?}
        class="container"
      >
        <div class="flex items-end gap-1 text-sm relative top-1.5 z-21">
          <%= for crumb <- @crumb do %>
            <span class="leading-none">{render_slot(crumb)}</span>
            <.icon
              name="hero-chevron-right-micro"
              class="size-3 opacity-60"
            />
          <% end %>

          <span class="opacity-50">&nbsp;</span>
        </div>
      </div>
    </div>

    <div class={[
      "z-20"
    ]}>
      <div class={[
        "border-b border-base-content/10 py-2",
        "transition",
        !@collapse? && "bg-base-200",
        @collapse? && "bg-base-300"
      ]}>
        <div class="container">
          <div class="flex items-center gap-2">
            <h2 class="grow text-lg sm:text-xl leading-none">
              {render_slot(@title)}
            </h2>
            <div class="flex gap-2">
              <.action_button title="spacer" icon="hero-arrows-up-down" class="invisible" />
              <%= if @done_event do %>
                <Shortcut.render key="x" direction="left">
                  <.action_button
                    class="bg-info/50 hover:bg-info transition"
                    data-testid="page-done"
                    icon="hero-x-mark-micro"
                    phx-click={@done_event}
                    title="Done"
                  />
                </Shortcut.render>
              <% else %>
                {render_slot(@actions)}
              <% end %>
            </div>
          </div>

          <div
            id="layout-dialog-wrapper"
            phx-hook="AutoAnimate"
            data-auto-animate-resize-only
            class={[
              "relative",
              @dialog? && "pb-2"
            ]}
          >
            {render_slot(@dialog)}
          </div>
        </div>
      </div>

      <div class={[
        "toolbar-container",
        "bg-base-200",
        "overflow-clip",
        "motion-safe:transition-[height,padding]",
        "motion-safe:duration-200",
        @toolbar? &&
          "h-[calc(--spacing(4)_+_var(--lexical-toolbar-height))]",
        @toolbar? && "sm:pt-4",
        !@toolbar? && "h-0"
      ]}>
        <div class={[
          "bg-base-300"
        ]}>
          {render_slot(@toolbar)}
        </div>
      </div>
    </div>
    """
  end

  attr :active?, :boolean, default: false
  attr :class, :string, default: ""
  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :navigate, :string, default: nil
  attr :patch, :string, default: nil
  attr :rest, :global, include: ~w(disabled)

  def action_button(assigns) do
    attrs =
      Map.merge(assigns.rest, %{
        "aria-label": assigns.title,
        title: assigns.title,
        class: [
          "btn btn-sm btn-circle hover:bg-info border-none",
          !assigns.active? && "bg-transparent",
          assigns.active? && "bg-info",
          assigns.class
        ]
      })

    assigns = assign(assigns, :attrs, attrs)

    ~H"""
    <.link :if={@patch || @navigate} patch={@patch} navigate={@navigate} {@attrs}>
      <.icon name={@icon} />
    </.link>
    <button :if={is_nil(@patch) && is_nil(@navigate)} type="button" {@attrs}>
      <.icon name={@icon} />
    </button>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end
