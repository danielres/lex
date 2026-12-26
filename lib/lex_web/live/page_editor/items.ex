defmodule LexWeb.Live.PageEditor.Items do
  use LexWeb, :live_view
  use LiveDelegate, path: [:item_picker]

  alias LexWeb.Live.Item

  def on_mount(_params, _session, socket), do: reset(socket)
  def reset(socket), do: delegate_assign(socket, nil)

  def open_event, do: delegate_event("open")

  def preview_event, do: delegate_event("preview")

  @impl true
  def handle_event("preview", %{"id" => id}, socket) do
    html =
      case Item.load(id, socket.assigns.scope) do
        {:ok, data} -> Item.Preview.to_html(data)
        :unavailable -> nil
      end

    {:reply, %{html: html}, socket}
  end

  def handle_event("open", _params, socket) do
    case Item.Picker.load(socket.assigns.scope) do
      {:ok, picker} ->
        {:noreply, delegate_assign(socket, picker)}

      {:error, _error} ->
        socket = socket |> put_flash(:error, "Could not load items.") |> finish(nil)
        {:noreply, socket}
    end
  end

  def handle_event("filter", %{"id" => id}, socket) do
    picker = Item.Picker.toggle_filter(socket.assigns.item_picker, id)
    {:noreply, delegate_assign(socket, picker)}
  end

  def handle_event("select", %{"id" => id}, socket), do: {:noreply, finish(socket, id)}
  def handle_event("cancel", _params, socket), do: {:noreply, finish(socket, nil)}

  defp finish(socket, id) do
    socket |> reset() |> push_event("item_picker_closed", %{id: id})
  end

  attr :picker, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <dialog
      id="page-item-picker"
      aria-labelledby="page-item-picker-title"
      class="modal"
      data-cancel={delegate_event("cancel")}
      phx-hook="ItemPicker"
      phx-mounted={JS.ignore_attributes("open")}
    >
      <div class="modal-box max-w-2xl">
        <div class="flex items-center justify-between mb-3">
          <h2 id="page-item-picker-title" class="text-xl font-semibold">Insert item</h2>
          <button
            aria-label="Cancel"
            class="btn btn-circle btn-sm btn-ghost"
            phx-click={delegate_event("cancel")}
            type="button"
          >
            <.icon name="hero-x-mark" />
          </button>
        </div>
        <Item.Picker.render
          picker={@picker}
          on_filter={delegate_event("filter")}
          on_select={delegate_event("select")}
        />
      </div>
    </dialog>
    """
  end
end
