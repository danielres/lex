defmodule LexWeb.Live.Item.Picker do
  use LexWeb, :html

  alias Lex.Items
  alias LexWeb.Components.Modal
  alias LexWeb.Live.Item

  defstruct [:entries, :types, :filter]

  def load(scope) do
    with {:ok, items} <- Items.list(scope),
         {:ok, schemas} <- Items.list_type_schemas(scope) do
      entries = Enum.map(items, &Item.to_entry/1)
      types = Map.new(schemas, &{&1["id"], &1})
      {:ok, %__MODULE__{entries: entries, types: types}}
    end
  end

  def toggle_filter(%{filter: id} = picker, id), do: %{picker | filter: nil}
  def toggle_filter(picker, id), do: %{picker | filter: id}

  defp options(picker) do
    counts = Enum.frequencies_by(picker.entries, & &1["type_id"])

    for {id, type} <- picker.types, count = counts[id] do
      %{id: id, name: type["name"], count: count, active?: picker.filter == id}
    end
  end

  attr :picker, :map, required: true
  attr :on_close, :string, required: true
  attr :on_filter, :string, required: true
  attr :on_select, :string, required: true

  def render(assigns) do
    ~H"""
    <Modal.render id="page-item-picker" on_close={@on_close}>
      <:title>Insert item</:title>
      <:header>
        <Item.Components.type_buttons
          class="flex flex-wrap gap-2 pb-3"
          on_select={@on_filter}
          options={options(@picker)}
        />
      </:header>
      <p :if={@picker.entries == []} class="text-sm opacity-70">No items yet.</p>
      <div class="grid grid-cols-[1fr_auto] gap-x-4">
        <button
          :for={item <- @picker.entries}
          :if={is_nil(@picker.filter) or @picker.filter == item["type_id"]}
          class={[
            "col-span-full grid grid-cols-subgrid items-baseline",
            "py-2 border-b border-base-content/20 text-left text-sm clickable"
          ]}
          phx-click={@on_select}
          phx-value-id={item["id"]}
          type="button"
        >
          <Item.Preview.render item={item} type={@picker.types[item["type_id"]]} />
        </button>
      </div>
    </Modal.render>
    """
  end
end
