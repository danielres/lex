defmodule LexWeb.Live.PageEditor.Editing.ButtonToggle do
  use LexWeb, :html
  use LiveDelegate, path: [:editing]

  alias LexWeb.Components.Shortcut
  alias LexWeb.Layouts

  attr :active?, :boolean, required: true
  attr :saving?, :boolean, required: true

  def render(assigns) do
    ~H"""
    <Shortcut.render key="e" direction="bottom">
      <Layouts.action_button
        active?={@active?}
        data-testid="editing-toggle"
        disabled={@saving?}
        title={button_label(@active?, @saving?)}
        phx-click={delegate_event("toggle")}
        icon="hero-pencil-mini"
      />
    </Shortcut.render>
    """
  end

  defp button_label(_, true), do: "Saving document"
  defp button_label(true, false), do: "End editing"
  defp button_label(_, false), do: "Enable editing"
end
