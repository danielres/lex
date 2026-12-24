defmodule LexWeb.ItemTypesLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Items
  alias Lex.Items.Schema
  alias Lex.Scope
  alias LexWeb.ItemTypeLive
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    scope = socket.assigns.scope

    if Scope.space_owner?(scope) do
      if connected?(socket), do: Items.subscribe(scope.space.id)

      socket = socket |> delegate_mount(params, session) |> load_types() |> assign(:form, nil)
      {:ok, socket}
    else
      {:ok, redirect(socket, to: Path.items(scope))}
    end
  end

  @impl true
  def handle_info(%Notification{resource: Items.Type}, socket),
    do: {:noreply, load_types(socket)}

  def handle_info(%Notification{resource: Items.Item}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("cancel", _params, socket), do: {:noreply, assign(socket, :form, nil)}

  def handle_event("add-type", _params, %{assigns: %{form: nil}} = socket) do
    socket =
      socket
      |> assign(form: %{source: "", json: Schema.blank_json(), error: nil})

    {:noreply, socket}
  end

  def handle_event(
        "type-source",
        %{"type" => %{"source" => source}},
        %{assigns: %{form: %{} = form}} = socket
      ) do
    case type_source_json(socket.assigns.types, source) do
      nil ->
        {:noreply, socket}

      json ->
        socket =
          socket
          |> assign(form: %{form | source: source, json: json, error: nil})

        {:noreply, socket}
    end
  end

  def handle_event(
        "save-type",
        %{"type" => %{"json" => json}},
        %{assigns: %{form: %{} = form}} = socket
      )
      when is_binary(json) do
    with {:ok, schema} <- Schema.decode(json),
         {:ok, _type} <- Ash.create(Items.Type, %{schema: schema}, scope: socket.assigns.scope) do
      {:noreply, socket |> load_types() |> assign(:form, nil)}
    else
      {:error, error} ->
        message = if is_binary(error), do: error, else: Exception.message(error)

        socket =
          socket
          |> assign(form: %{form | json: json, error: message})

        {:noreply, socket}
    end
  end

  def handle_event(event, _params, socket)
      when event in ~w(add-type type-source save-type),
      do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app active="items" flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head done_event={if @form, do: "cancel"}>
          <:crumb><.link class="clickable" navigate={Path.items(@scope)}>Items</.link></:crumb>
          <:title>Types</:title>
        </Layouts.page_head>
      </:page_head>

      <.index
        :if={is_nil(@form)}
        class="max-w-2xl space-y-3"
        scope={@scope}
        types={@types}
      />
      <ItemTypeLive.Editor.render
        :if={@form}
        class="max-w-2xl space-y-3"
        form={@form}
        heading="Add type"
      >
        <.form for={%{}} as={:type} phx-change="type-source">
          <.input
            id="item-type-source"
            label="Start from"
            name="type[source]"
            options={[
              {"Scratch", ""} | Enum.map(@types, &{&1["name"], &1["id"]})
            ]}
            type="select"
            value={@form.source}
          />
        </.form>
      </ItemTypeLive.Editor.render>
    </Layouts.app>
    """
  end

  attr :types, :list, required: true
  attr :class, :string, default: ""
  attr :scope, :map, required: true

  defp index(assigns) do
    ~H"""
    <section class={@class} data-testid="item-types">
      <div class="flex justify-end">
        <Layouts.action_button
          icon="hero-plus-micro"
          phx-click="add-type"
          title="Add type"
        />
      </div>

      <ul class="divide-y divide-base-content/10 border-y border-base-content/10">
        <li :for={type <- @types}>
          <.link
            class="flex items-center gap-4 py-3 clickable"
            navigate={Path.item_type(@scope, type["id"])}
          >
            <span class="sr-only">View</span>
            <span class="grow font-semibold text-sm">{type["name"]}</span>
            <%= if Schema.Presets.fetch(type["id"]) do %>
              <span class="badge badge-sm text-base-content/80 badge-neutral">
                Preset
              </span>
            <% else %>
              <span class="badge badge-sm badge-secondary">
                Custom
              </span>
            <% end %>
          </.link>
        </li>
      </ul>
    </section>
    """
  end

  defp load_types(socket) do
    case Items.list_type_schemas(socket.assigns.scope) do
      {:ok, types} ->
        assign(socket, :types, types)

      {:error, _error} ->
        socket
        |> assign_new(:types, &Schema.Presets.all/0)
        |> put_flash(:error, "Could not load item types.")
    end
  end

  defp type_source_json(_types, ""), do: Schema.blank_json()

  defp type_source_json(types, id) do
    case Items.find_type_schema(types, id) do
      nil -> nil
      type -> type |> Map.update!("name", &(&1 <> " copy")) |> Schema.to_json()
    end
  end
end
