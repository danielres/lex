defmodule LexWeb.LibraryLive.Items.Index do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items, :index]

  alias LexWeb.LibraryLive.Items

  alias LexWeb.LibraryLive.Items.Components.FieldValue
  alias LexWeb.LibraryLive.Items.Components.Label
  alias LexWeb.LibraryLive.Types
  alias LexWeb.LibraryLive.Types.Definition

  @impl true
  def handle_event("open", %{"id" => id}, socket), do: {:noreply, Items.open(socket, id)}

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :class, :string, default: ""
  attr :ready?, :boolean, required: true
  attr :empty?, :boolean, required: true
  attr :item_stream, :any, required: true
  attr :types, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <section class={@class}>
      <p :if={!@ready?} role="status">Loading Library…</p>
      <p :if={@ready? and @empty?} class="text-sm opacity-70">No items yet.</p>

      <ul id="library-items" phx-update="stream" class="divide-y divide-base-content/20">
        <li :for={{dom_id, item} <- @item_stream} id={dom_id}>
          <.item_row item={item} type={Types.fetch(@types, item["type_id"])} />
        </li>
      </ul>
    </section>
    """
  end

  attr :item, :map, required: true
  attr :type, :map, required: true

  defp item_row(%{type: %{"preview" => preview}} = assigns) when is_list(preview) do
    fields = Definition.presentation_fields(assigns.type, "preview", assigns.item["provider"])
    assigns = assign(assigns, :fields, fields)

    ~H"""
    <div class="flex flex-wrap items-baseline gap-x-4 gap-y-1 py-2 text-sm">
      <%= for field <- @fields do %>
        <% value = Definition.item_value(@item, field["key"]) %>
        <div :if={value not in [nil, ""]} class="min-w-0 break-words">
          <span
            :if={!is_nil(field["label_override"])}
            class={["text-sm opacity-70", Label.hidden_class(field)]}
          >
            {field["label"]}
          </span>
          <%= if field["key"] == "title" do %>
            <.view_button id={@item["id"]} class="clickable text-left">{value}</.view_button>
          <% else %>
            <div class="opacity-60 text-xs">
              <FieldValue.render type={field["type"]} value={value} />
            </div>
          <% end %>
        </div>
      <% end %>

      <Label.type_name name={@type["name"]} class="ml-auto" />

      <.view_button
        :if={!Enum.any?(@fields, &(&1["key"] == "title"))}
        aria_label={"View #{@item["title"]}"}
        class="btn btn-ghost btn-sm"
        id={@item["id"]}
      >
        View
      </.view_button>
    </div>
    """
  end

  defp item_row(assigns) do
    ~H"""
    <.view_button
      class="flex w-full items-baseline justify-between gap-4 py-2 text-left text-sm"
      id={@item["id"]}
    >
      <span class="clickable wrap-break-word">{@item["title"]}</span>
      <Label.type_name name={@type["name"]} class="shrink-0" />
    </.view_button>
    """
  end

  attr :aria_label, :string, default: nil
  attr :class, :string, required: true
  attr :id, :string, required: true
  slot :inner_block, required: true

  defp view_button(assigns) do
    ~H"""
    <button
      aria-label={@aria_label}
      class={@class}
      phx-click={delegate_event("open")}
      phx-value-id={@id}
      type="button"
    >
      {render_slot(@inner_block)}
    </button>
    """
  end
end
