defmodule LexWeb.Live.Item.Modal do
  use LexWeb, :html

  alias LexWeb.Live.Item
  alias LexWeb.Router.Path

  attr :item, :map, required: true
  attr :on_close, :string, required: true
  attr :scope, Lex.Scope, required: true
  attr :type, :map, required: true

  def render(assigns) do
    ~H"""
    <Item.Components.dialog id="item-modal" on_close={@on_close}>
      <:title>
        {@item["title"]}
        <Item.Components.type_name :if={@type} name={@type["name"]} class="ml-2" />
      </:title>
      <Item.Details.render item={@item} type={@type} />
      <div class="modal-action">
        <.link class="btn btn-sm" navigate={Path.item(@scope, @item["id"])}>Open item</.link>
      </div>
    </Item.Components.dialog>
    """
  end
end
