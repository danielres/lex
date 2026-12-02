defmodule LexWeb.SpaceLive.Updates do
  use LexWeb, :live_view
  use LiveDelegate, path: [:updates]

  def on_mount(_params, _session, socket) do
    socket |> delegate_assign(%{data: []})
  end

  @impl true
  def render(assigns) do
    ~H"""
      Updates list
    """
  end
end
