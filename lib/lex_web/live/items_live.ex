defmodule LexWeb.ItemsLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership.Access
  alias Lex.Items, as: Catalog
  alias Lex.Items.Item
  alias Lex.Items.ItemType
  alias Lex.Items.Presets
  alias Lex.Scope
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias LexWeb.ItemsLive.Items
  alias LexWeb.ItemsLive.Items.Components.Label
  alias LexWeb.ItemsLive.Items.Form
  alias LexWeb.ItemsLive.Items.Index
  alias LexWeb.ItemsLive.Items.Show
  alias LexWeb.ItemsLive.Items.Taggings
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:items, Items, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    if connected?(socket), do: Catalog.subscribe(socket.assigns.scope.space.id)

    socket =
      socket
      |> delegate_mount(params, session)
      |> load_types()
      |> Items.refresh_previews()

    {:ok, socket}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{live_action: :index}} = socket) do
    {:noreply, show_index(socket)}
  end

  def handle_params(%{"id" => id}, _uri, socket) do
    {:noreply, socket |> Form.close() |> Items.open(id)}
  end

  @impl true
  def handle_event("back", _params, %{assigns: %{live_action: :index}} = socket) do
    {:noreply, show_index(socket)}
  end

  @impl true
  def handle_info(%Notification{resource: ItemType}, socket) do
    {:noreply, socket |> load_types() |> Items.refresh_previews()}
  end

  def handle_info(%Notification{resource: Item, data: item, action: action}, socket) do
    {:noreply, Items.sync_item(socket, action.type, item.id)}
  end

  def handle_info(%Notification{resource: resource} = notification, socket)
      when resource in [Tagging, Topic] do
    {:noreply, Taggings.handle_info(notification, socket)}
  end

  defp load_types(socket) do
    case Catalog.list_type_schemas(socket.assigns.scope) do
      {:ok, types} ->
        assign(socket, :types, types)

      {:error, _error} ->
        socket
        |> assign_new(:types, &Presets.all/0)
        |> put_flash(:error, "Could not load item types.")
    end
  end

  defp show_index(socket), do: socket |> Form.close() |> Items.deselect() |> assign(:mode, :list)

  @impl true
  def handle_async(:data_fetcher_lookup, result, socket),
    do: {:noreply, Form.finish_lookup(socket, result)}

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :can_author?, Access.can?(assigns.scope, :author_shared_content))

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
            <Label.type_name
              :if={type = Catalog.find_type_schema(@types, @items.selected["type_id"])}
              name={type["name"]}
              class="ml-2"
            />
          </:title>
          <:actions :if={@mode in [:list, :view]}>
            <.action_buttons can_author?={@can_author?} mode={@mode} scope={@scope} />
          </:actions>
        </Layouts.page_head>
      </:page_head>

      <:page_extras :if={@mode == :view}>
        <.page_extras items={@items} scope={@scope} />
      </:page_extras>

      <div id="items-page" phx-hook="Items">
        <Index.render
          class={@mode != :list && "hidden"}
          scope={@scope}
          empty?={MapSet.size(@items.preview_ids) == 0}
          item_stream={@streams.items}
          types={@types}
        />

        <Show.render
          :if={@mode == :view}
          item={@items.selected}
          types={@types}
        />

        <Form.render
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

  attr :items, :map, required: true
  attr :scope, :map, required: true

  def page_extras(assigns) do
    ~H"""
    <div class={[
      "transition",
      "py-2",
      "border-b border-base-content/10",
      @items.taggings.expanded? && "bg-base-300"
    ]}>
      <div
        phx-hook="AutoAnimate"
        id="item-topics-panel"
        class={[
          "relative",
          "container",
          "py-3"
        ]}
      >
        <div class="flex justify-end">
          <div class={[
            "flex gap-2",
            "-mt-1",
            if(@items.taggings.expanded?, do: "mb-3", else: "-mb-8")
          ]}>
            <Taggings.button_add :if={@items.taggings.expanded?} data={@items.taggings} />
            <Taggings.button_toggle data={@items.taggings} />
          </div>
        </div>

        <%= if @items.taggings.expanded? do %>
          <Taggings.expanded data={@items.taggings} scope={@scope} />
        <% else %>
          <Taggings.compact data={@items.taggings} scope={@scope} />
        <% end %>
      </div>
    </div>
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
