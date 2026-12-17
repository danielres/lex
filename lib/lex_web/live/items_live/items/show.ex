defmodule LexWeb.ItemsLive.Items.Show do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items, :show]

  alias Lex.Accounts.Membership.Access
  alias LexWeb.ItemsLive.Items.Components.FieldValue
  alias LexWeb.ItemsLive.Items.Components.MediaEmbed
  alias LexWeb.ItemsLive.Items.Form
  alias LexWeb.ItemsLive.Items.Taggings
  alias Lex.Items, as: Catalog
  alias Lex.Items.Schema
  alias Lex.Items.Schema.Field

  @impl true
  def handle_event("edit", _params, %{assigns: %{mode: :view, items: %{selected: item}}} = socket) do
    type = Catalog.find_type_schema(socket.assigns.types, item["type_id"])

    if Access.can?(socket.assigns.scope, :author_shared_content),
      do:
        {:noreply,
         socket |> Taggings.hide_controls() |> assign(:mode, :edit_item) |> Form.open(type, item)},
      else: {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :class, :string, default: ""
  attr :item, :map, required: true
  attr :types, :list, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <section class={@class} data-testid="item-detail">
      <% type = Catalog.find_type_schema(@types, @item["type_id"]) %>
      <%!-- <div class="flex flex-wrap items-start gap-2 mb-2"> --%>
      <%!--   <Components.type_name name={type["name"]} class="ml-auto shrink-0 text-right" /> --%>
      <%!-- </div> --%>

      <div class="space-y-6">
        <%= for entry <- Schema.presentation_fields(type, "view") do %>
          <%= case entry do %>
            <% {:embed, key} -> %>
              <MediaEmbed.render url={Schema.item_value(@item, key)} />
            <% %Field{} = field -> %>
              <% value = Schema.item_value(@item, field.key) %>
              <dl :if={value not in [nil, ""]}>
                <dt class={if field.label_hidden?, do: "sr-only", else: "small-caps"}>
                  {field.label}
                </dt>
                <dd class="text-sm opacity-80 break-words">
                  <FieldValue.render type={field.type} value={value} />
                </dd>
              </dl>
          <% end %>
        <% end %>
      </div>
    </section>
    """
  end
end
