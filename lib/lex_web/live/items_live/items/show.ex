defmodule LexWeb.ItemsLive.Items.Show do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items, :show]

  alias Lex.Accounts.Membership.Access
  alias LexWeb.ItemsLive.Items

  alias LexWeb.ItemsLive.Items.Components.FieldValue
  alias LexWeb.ItemsLive.Items.Components.Label
  alias LexWeb.ItemsLive.Items.Components.MediaEmbed
  alias LexWeb.ItemsLive.Items.Form
  alias LexWeb.ItemsLive.Types
  alias Lex.Items.Definition

  @impl true
  def handle_event("edit", _params, %{assigns: %{mode: :view, items: %{selected: item}}} = socket) do
    type = Types.fetch(socket.assigns.types, item["type_id"])

    if Access.can?(socket.assigns.scope, :author_shared_content),
      do: {:noreply, socket |> assign(:mode, :edit_item) |> Form.open(type, item)},
      else: {:noreply, socket}
  end

  def handle_event(
        "delete",
        %{"id" => id},
        %{assigns: %{mode: :view, items: %{selected: %{"id" => id}}}} = socket
      ) do
    {:noreply, Items.delete(socket, id)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :class, :string, default: ""
  attr :item, :map, required: true
  attr :can_author?, :boolean, required: true
  attr :types, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <section class={@class} data-testid="item-detail">
      <% type = Types.fetch(@types, @item["type_id"]) %>
      <Label.type_name name={type["name"]} class="block" />

      <div class="space-y-3">
        <%= for field <- Definition.presentation_fields(type, "view", @item["provider"]) do %>
          <%= if key = field["embed"]["from"] do %>
            <MediaEmbed.render url={Definition.item_value(@item, key)} />
          <% else %>
            <% value = Definition.item_value(@item, field["key"]) %>
            <%= if field["key"] == "title" do %>
              <p
                :if={!is_nil(field["label_override"])}
                class={["small-caps", Label.hidden_class(field)]}
              >
                {field["label"]}
              </p>
              <h2 class="text-xl font-semibold">{value}</h2>
            <% else %>
              <dl :if={value not in [nil, ""]}>
                <dt class={["small-caps", Label.hidden_class(field)]}>
                  {field["label"]}
                </dt>
                <dd class="text-sm opacity-80 break-words">
                  <FieldValue.render type={field["type"]} value={value} />
                </dd>
              </dl>
            <% end %>
          <% end %>
        <% end %>
      </div>

      <div :if={@can_author?} class="flex gap-2">
        <button class="btn btn-sm" phx-click={delegate_event("edit")} type="button">Edit item</button>
        <button
          class="btn btn-soft btn-error btn-sm"
          data-confirm="Delete this item?"
          phx-click={delegate_event("delete")}
          phx-value-id={@item["id"]}
          type="button"
        >
          Delete item
        </button>
      </div>
    </section>
    """
  end
end
