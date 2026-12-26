defmodule LexWeb.Live.PageEditor.Items do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items]

  alias LexWeb.Live.Item

  def on_mount(_params, _session, socket), do: reset(socket)
  def reset(socket), do: delegate_assign(socket, nil)

  def open_event, do: delegate_event("open")
  def preview_event, do: delegate_event("preview")
  def show_event, do: delegate_event("show")

  @impl true
  def handle_event("preview", %{"id" => id}, socket) do
    html =
      case Item.load(id, socket.assigns.scope) do
        {:ok, data} -> Item.Preview.to_html(data)
        :unavailable -> nil
      end

    {:reply, %{html: html}, socket}
  end

  def handle_event("show", %{"id" => id}, socket) do
    case Item.load(id, socket.assigns.scope) do
      {:ok, data} -> {:noreply, delegate_assign(socket, data)}
      :unavailable -> {:noreply, put_flash(socket, :error, "Item unavailable.")}
    end
  end

  def handle_event("close", _params, socket), do: {:noreply, reset(socket)}

  def handle_event("open", _params, socket) do
    case Item.Picker.load(socket.assigns.scope) do
      {:ok, picker} ->
        {:noreply, delegate_assign(socket, picker)}

      {:error, _error} ->
        socket = socket |> put_flash(:error, "Could not load items.") |> finish(nil)
        {:noreply, socket}
    end
  end

  def handle_event("filter", %{"id" => id}, %{assigns: %{items: %Item.Picker{}}} = socket) do
    picker = Item.Picker.toggle_filter(socket.assigns.items, id)
    {:noreply, delegate_assign(socket, picker)}
  end

  def handle_event("select", %{"id" => id}, socket), do: {:noreply, finish(socket, id)}
  def handle_event("cancel", _params, socket), do: {:noreply, finish(socket, nil)}

  defp finish(socket, id) do
    socket |> reset() |> push_event("item_picker_closed", %{id: id})
  end

  attr :dialog, :map, required: true
  attr :scope, Lex.Scope, required: true

  @impl true
  def render(%{dialog: %Item.Picker{}} = assigns) do
    ~H"""
    <Item.Components.dialog id="page-item-picker" on_close={delegate_event("cancel")}>
      <:title>Insert item</:title>
      <Item.Picker.render
        picker={@dialog}
        on_filter={delegate_event("filter")}
        on_select={delegate_event("select")}
      />
    </Item.Components.dialog>
    """
  end

  def render(assigns) do
    ~H"""
    <Item.Modal.render
      item={@dialog.item}
      on_close={delegate_event("close")}
      scope={@scope}
      type={@dialog.type}
    />
    """
  end
end
