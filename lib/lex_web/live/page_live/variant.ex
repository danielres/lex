defmodule LexWeb.PageLive.Variant do
  @moduledoc false

  alias Ash.Notifier.Notification

  def handle_event(event, params, socket) do
    variant = socket.assigns.variant
    variant.handle_event(event, params, socket)
  end

  def handle_info(%Notification{} = notification, socket) do
    variant = socket.assigns.variant
    variant.handle_info(notification, socket)
  end

  def handle_info(_message, socket), do: {:noreply, socket}
end
