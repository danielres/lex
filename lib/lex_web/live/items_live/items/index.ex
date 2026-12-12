defmodule LexWeb.ItemsLive.Items.Index do
  use LexWeb, :html

  alias Lex.Items, as: Catalog
  alias Lex.Items.Schema
  alias LexWeb.ItemsLive.Items.Components.{FieldValue, Label}
  alias LexWeb.Router.Path

  attr :scope, :map, required: true
  attr :class, :string, default: ""
  attr :empty?, :boolean, required: true
  attr :item_stream, :any, required: true
  attr :types, :list, required: true

  def render(assigns) do
    ~H"""
    <section class={@class}>
      <p :if={@empty?} class="text-sm opacity-70">No items yet.</p>

      <ul id="items" phx-update="stream" class="divide-y divide-base-content/20">
        <li :for={{dom_id, item} <- @item_stream} id={dom_id}>
          <.item_row
            scope={@scope}
            item={item}
            type={Catalog.find_type_schema(@types, item["type_id"])}
          />
        </li>
      </ul>
    </section>
    """
  end

  attr :scope, :map, required: true
  attr :item, :map, required: true
  attr :type, :map, required: true

  defp item_row(%{type: %{"preview" => preview}} = assigns) when is_list(preview) do
    fields = Schema.presentation_fields(assigns.type, "preview")
    assigns = assigns |> assign(fields: fields)

    ~H"""
    <div class="flex flex-wrap items-baseline gap-x-4 gap-y-1 py-2 text-sm">
      <%= for field <- @fields do %>
        <% value = Schema.item_value(@item, field["key"]) %>
        <div :if={value not in [nil, ""]} class="min-w-0 break-words">
          <span
            :if={!is_nil(field["label_override"])}
            class={["text-sm opacity-70", Label.hidden_class(field)]}
          >
            {field["label"]}
          </span>
          <%= if field["key"] == "title" do %>
            <.view_link path={Path.item(@scope, @item["id"])} class="clickable text-left">{value}</.view_link>
          <% else %>
            <div class="opacity-60 text-xs">
              <FieldValue.render type={field["type"]} value={value} />
            </div>
          <% end %>
        </div>
      <% end %>

      <Label.type_name name={@type["name"]} class="ml-auto" />

      <.view_link
        :if={!Enum.any?(@fields, &(&1["key"] == "title"))}
        aria_label={"View #{@item["title"]}"}
        class="btn btn-ghost btn-sm"
        path={Path.item(@scope, @item["id"])}
      >
        View
      </.view_link>
    </div>
    """
  end

  defp item_row(assigns) do
    ~H"""
    <.view_link
      class="flex w-full items-baseline justify-between gap-4 py-2 text-left text-sm"
      path={Path.item(@scope, @item["id"])}
    >
      <span class="clickable wrap-break-word">{@item["title"]}</span>
      <Label.type_name name={@type["name"]} class="shrink-0" />
    </.view_link>
    """
  end

  attr :aria_label, :string, default: nil
  attr :class, :string, required: true
  attr :path, :string, required: true
  slot :inner_block, required: true

  defp view_link(assigns) do
    ~H"""
    <.link
      aria-label={@aria_label}
      class={@class}
      patch={@path}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end
end
