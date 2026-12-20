defmodule LexWeb.ItemsLive.Show do
  use LexWeb, :live_view
  use LiveDelegate, path: [:show]

  alias Lex.Accounts.Membership.Access
  alias Lex.Items.Schema
  alias LexWeb.ItemsLive
  alias LexWeb.ItemsLive.Components

  @impl true
  def handle_event("edit", _params, %{assigns: %{mode: :view, selected: item}} = socket) do
    type = ItemsLive.Types.for_item(socket.assigns.types, item)

    if Access.can?(socket.assigns.scope, :author_shared_content),
      do:
        {:noreply,
         socket
         |> ItemsLive.Taggings.collapse()
         |> assign(:mode, :edit_item)
         |> ItemsLive.Form.open(type, item)},
      else: {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :class, :string, default: ""
  attr :item, :map, required: true
  attr :type, :map, required: true

  @impl true
  def render(assigns) do
    fields = assigns.item["fields"]

    {entries, other_fields} =
      case assigns.type do
        nil -> {[], fields}
        type -> {Schema.presentation_fields(type, "view"), Schema.other_fields(type, fields)}
      end

    assigns = assign(assigns, entries: entries, other_fields: other_fields)

    ~H"""
    <section class={@class} data-testid="item-detail">
      <div class="space-y-6">
        <p :if={is_nil(@type)}>This item’s type is unavailable.</p>
        <%= for entry <- @entries do %>
          <%= case entry do %>
            <% {:embed, key} -> %>
              <Components.MediaEmbed.render url={Schema.embed_url(@type, @item, key)} />
            <% %Schema.Field{} = field -> %>
              <% value = Schema.item_value(@item, field.key) %>
              <dl :if={value not in [nil, ""]}>
                <dt class={if field.label_hidden?, do: "sr-only", else: "small-caps"}>
                  {field.label}
                </dt>
                <dd class="text-sm opacity-80 break-words">
                  <Components.FieldValue.render type={field.type} value={value} />
                </dd>
              </dl>
          <% end %>
        <% end %>
        <Components.OtherFields.render fields={@other_fields}>
          <:title><span class="small-caps">Other</span></:title>
        </Components.OtherFields.render>
      </div>
    </section>
    """
  end
end
