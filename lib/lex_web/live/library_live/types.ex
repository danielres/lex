defmodule LexWeb.LibraryLive.Types do
  use LexWeb, :live_view
  use LiveDelegate, path: [:types]

  alias Lex.Scope
  alias LexWeb.LibraryLive.Types.Definition
  alias LexWeb.LibraryLive.Types.Presets

  def on_mount(_params, _session, socket) do
    delegate_assign(socket, %{presets: Presets.all(), custom: [], selected: nil, form: nil})
  end

  def restore(socket, definitions) do
    delegate_assign(socket, :custom, Definition.restore_types(definitions))
  end

  def all(types), do: types.presets ++ types.custom

  def fetch(types, id), do: Enum.find(all(types), &(&1["id"] == id))

  @impl true
  def handle_event("manage", _params, %{assigns: %{ready?: true}} = socket) do
    if Scope.space_owner?(socket.assigns.scope),
      do: {:noreply, socket |> assign(:mode, :types) |> delegate_assign(:form, nil)},
      else: {:noreply, socket}
  end

  def handle_event("add-type", _params, %{assigns: %{mode: :types}} = socket) do
    if Scope.space_owner?(socket.assigns.scope) do
      {:noreply, open_type_form(socket, nil, Definition.blank_json())}
    else
      {:noreply, socket}
    end
  end

  def handle_event("view-type", %{"id" => id}, %{assigns: %{mode: :types}} = socket) do
    with true <- Scope.space_owner?(socket.assigns.scope),
         %{} = type <- fetch(socket.assigns.types, id) do
      {:noreply, socket |> assign(:mode, :type_view) |> delegate_assign(:selected, type)}
    else
      _other -> {:noreply, socket}
    end
  end

  def handle_event("edit-type", %{"id" => id}, %{assigns: %{mode: :types}} = socket) do
    with true <- Scope.space_owner?(socket.assigns.scope),
         %{} = type <- Enum.find(socket.assigns.types.custom, &(&1["id"] == id)) do
      {:noreply, open_type_form(socket, id, Definition.to_json(type))}
    else
      _other -> {:noreply, socket}
    end
  end

  def handle_event(
        "type-source",
        %{"type" => %{"source" => source}},
        %{assigns: %{mode: :type_form, types: %{form: %{id: nil} = form}}} = socket
      ) do
    case type_source_json(socket.assigns.types, source) do
      nil ->
        {:noreply, socket}

      json ->
        {:noreply,
         delegate_assign(socket, :form, %{form | source: source, json: json, error: nil})}
    end
  end

  def handle_event(
        "save-type",
        %{"type" => %{"json" => json}},
        %{assigns: %{mode: :type_form, types: %{form: form}}} = socket
      )
      when is_binary(json) do
    if Scope.space_owner?(socket.assigns.scope) do
      case Definition.parse(json, form.id || Ecto.UUID.generate()) do
        {:ok, type} ->
          {:noreply, save_type(socket, type, form.id)}

        {:error, message} ->
          {:noreply, delegate_assign(socket, :form, %{form | json: json, error: message})}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :types, :map, required: true
  attr :class, :string, default: ""

  def index(assigns) do
    ~H"""
    <section class={@class}>
      <div class="flex items-center justify-between gap-4">
        <h2 class="text-xl font-semibold">Types</h2>
        <button class="btn btn-sm" phx-click={delegate_event("add-type")} type="button">Add type</button>
      </div>

      <ul class="divide-y divide-base-300">
        <li :for={type <- @types.presets} class="flex items-center gap-4 py-2">
          <span class="grow">{type["name"]}</span>
          <span class="text-sm opacity-70">Preset</span>
          <button
            aria-label={"View #{type["name"]}"}
            class="btn btn-ghost btn-sm"
            phx-click={delegate_event("view-type")}
            phx-value-id={type["id"]}
            type="button"
          >
            View
          </button>
        </li>
        <li :for={type <- @types.custom} class="flex items-center gap-4 py-2">
          <span class="grow">{type["name"]}</span>
          <button
            aria-label={"Edit #{type["name"]}"}
            class="btn btn-ghost btn-sm"
            phx-click={delegate_event("edit-type")}
            phx-value-id={type["id"]}
            type="button"
          >
            Edit
          </button>
          <button
            aria-label={"View #{type["name"]}"}
            class="btn btn-ghost btn-sm"
            phx-click={delegate_event("view-type")}
            phx-value-id={type["id"]}
            type="button"
          >
            View
          </button>
        </li>
      </ul>
    </section>
    """
  end

  attr :types, :map, required: true
  attr :class, :string, default: ""

  def show(assigns) do
    ~H"""
    <section class={@class}>
      <h2 class="text-xl font-semibold">{@types.selected["name"]}</h2>
      <pre class="overflow-x-auto rounded bg-base-200 p-3 text-sm"><code>{Definition.to_json(@types.selected)}</code></pre>
    </section>
    """
  end

  attr :types, :map, required: true
  attr :class, :string, default: ""

  def editor(assigns) do
    ~H"""
    <section class={@class}>
      <h2 class="text-xl font-semibold">{if @types.form.id, do: "Edit type", else: "Add type"}</h2>

      <.form :if={!@types.form.id} for={%{}} as={:type} phx-change={delegate_event("type-source")}>
        <.input
          id="library-type-source"
          label="Start from"
          name="type[source]"
          options={[
            {"Scratch", ""} | Enum.map(@types.presets ++ @types.custom, &{&1["name"], &1["id"]})
          ]}
          type="select"
          value={@types.form.source}
        />
      </.form>

      <.form for={%{}} as={:type} class="space-y-3" phx-submit={delegate_event("save-type")}>
        <.input
          errors={List.wrap(@types.form.error)}
          id="library-type-json"
          label="Type definition (JSON)"
          name="type[json]"
          required
          rows="12"
          spellcheck="false"
          type="textarea"
          value={@types.form.json}
        />
        <button class="btn btn-sm" type="submit">Save type</button>
      </.form>
    </section>
    """
  end

  defp open_type_form(socket, id, json) do
    socket
    |> assign(:mode, :type_form)
    |> delegate_assign(:form, %{id: id, source: "", json: json, error: nil})
  end

  defp type_source_json(_types, ""), do: Definition.blank_json()

  defp type_source_json(types, id) do
    case fetch(types, id) do
      nil -> nil
      type -> type |> Map.update!("name", &(&1 <> " copy")) |> Definition.to_json()
    end
  end

  defp save_type(socket, type, nil) do
    types = socket.assigns.types.custom ++ [type]
    store_type(socket, type, types)
  end

  defp save_type(socket, type, id) do
    types =
      Enum.map(socket.assigns.types.custom, fn existing ->
        if existing["id"] == id, do: type, else: existing
      end)

    send(self(), :library_type_updated)
    store_type(socket, type, types)
  end

  defp store_type(socket, type, types) do
    socket
    |> assign(:mode, :types)
    |> delegate_assign(:custom, types)
    |> delegate_assign(:form, nil)
    |> push_event("library:store", %{collection: "types", id: type["id"], entry: type})
  end
end
