defmodule LexWeb.ItemsLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership.Access
  alias Lex.Items, as: Catalog
  alias Lex.Items.ItemType
  alias Lex.Scope
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:items, This.Items, info: false)
  delegate(:types, This.Types, events: false, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    if connected?(socket), do: Catalog.subscribe(socket.assigns.scope.space.id)

    socket =
      socket
      |> delegate_mount(params, session)
      |> This.Items.refresh_previews()

    {:ok, socket}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{live_action: :index}} = socket) do
    {:noreply, show_index(socket)}
  end

  def handle_params(%{"id" => id}, _uri, socket) do
    {:noreply, socket |> This.Items.Form.close() |> This.Items.open(id)}
  end

  @impl true
  def handle_event("back", _params, %{assigns: %{live_action: :index}} = socket) do
    {:noreply, show_index(socket)}
  end

  @impl true
  def handle_info(%Notification{resource: ItemType} = notification, socket) do
    {:noreply, socket} = This.Types.handle_info(notification, socket)
    {:noreply, This.Items.refresh_previews(socket)}
  end

  def handle_info(%Notification{} = notification, socket),
    do: This.Items.handle_info(notification, socket)

  defp show_index(socket),
    do: socket |> This.Items.Form.close() |> This.Items.deselect() |> assign(:mode, :list)

  @impl true
  def handle_async(:data_fetcher_lookup, result, socket),
    do: {:noreply, This.Items.Form.finish_lookup(socket, result)}

  @impl true
  def render(assigns) do
    assigns =
      assigns
      |> assign(:can_author?, Access.can?(assigns.scope, :author_shared_content))
      |> assign(:selected_type, This.Types.for_item(assigns.types, assigns.items.selected))

    ~H"""
    <Layouts.app active="items" flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head done_event={done_event(@mode)}>
          <:crumb>
            <span :if={@live_action == :index} class="opacity-80">Items</span>
            <.link :if={@live_action == :show} class="clickable" patch={Path.items(@scope)}>
              Items
            </.link>
          </:crumb>
          <:title>
            {page_title(@mode, @items.selected)}
            <This.Items.Components.type_name
              :if={@selected_type}
              name={@selected_type["name"]}
              class="ml-2"
            />
          </:title>
          <:actions :if={@mode in [:list, :view]}>
            <.action_buttons can_author?={@can_author?} mode={@mode} scope={@scope} />
          </:actions>
        </Layouts.page_head>
      </:page_head>

      <:page_extras :if={@mode == :view}>
        <This.Items.Taggings.render data={@items.taggings} scope={@scope} />
      </:page_extras>

      <div id="items-page" phx-hook="Items">
        <This.Items.Index.render
          class={@mode != :list && "hidden"}
          scope={@scope}
          empty?={MapSet.size(@items.preview_ids) == 0}
          item_stream={@streams.items}
          types={@types}
        />

        <This.Items.Show.render
          :if={@mode == :view}
          item={@items.selected}
          type={@selected_type}
        />

        <This.Items.Form.render
          :if={@mode in [:add_item, :edit_item]}
          can_author?={@can_author?}
          class="space-y-3"
          form={@items.form}
          mode={@mode}
          types={@types}
        />
      </div>
    </Layouts.app>
    """
  end

  attr :can_author?, :boolean, required: true
  attr :mode, :atom, required: true
  attr :scope, :map, required: true

  defp action_buttons(%{mode: :list} = assigns) do
    ~H"""
    <.link
      :if={Scope.space_owner?(@scope)}
      class="btn btn-ghost btn-sm"
      navigate={Path.item_types(@scope)}
    >
      Types
    </.link>

    <button
      :if={@can_author?}
      class="btn btn-sm"
      phx-click="items:form:add"
      type="button"
    >
      Add item
    </button>
    """
  end

  defp action_buttons(%{mode: :view} = assigns) do
    ~H"""
    <Layouts.action_button
      :if={@can_author?}
      icon="hero-pencil-mini"
      phx-click="items:show:edit"
      title="Edit item"
    />
    """
  end

  defp page_title(:list, _item), do: "Overview"
  defp page_title(:add_item, _item), do: "Add item"
  defp page_title(_mode, %{"title" => title}), do: title

  defp done_event(:add_item), do: "back"
  defp done_event(:edit_item), do: "items:form:cancel"
  defp done_event(_mode), do: nil
end
