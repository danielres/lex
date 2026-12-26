defmodule LexWeb.ItemsLive.Show do
  use LexWeb, :html

  alias Lex.Items.Schema
  alias LexWeb.ItemsLive, as: View
  alias LexWeb.Live.Item

  attr :class, :string, default: ""
  attr :item, :map, required: true
  attr :type, :map, required: true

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
              <View.Components.MediaEmbed.render url={Schema.embed_url(@type, @item, key)} />
            <% %Schema.Field{} = field -> %>
              <% value = Schema.item_value(@item, field.key) %>
              <dl :if={value not in [nil, ""]}>
                <dt class={if field.label_hidden?, do: "sr-only", else: "small-caps"}>
                  {field.label}
                </dt>
                <dd class="text-sm opacity-80 break-words">
                  <Item.Components.FieldValue.render
                    label={field.label}
                    type={field.type}
                    value={value}
                  />
                </dd>
              </dl>
          <% end %>
        <% end %>
        <View.Components.OtherFields.render fields={@other_fields}>
          <:title><span class="small-caps">Other</span></:title>
        </View.Components.OtherFields.render>
      </div>
    </section>
    """
  end
end
