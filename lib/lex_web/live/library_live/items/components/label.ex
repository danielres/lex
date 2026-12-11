defmodule LexWeb.LibraryLive.Items.Components.Label do
  use LexWeb, :html

  attr :name, :string, required: true
  attr :class, :string, default: ""

  def type_name(assigns) do
    ~H"""
    <span class={["text-sm opacity-70 small-caps", @class]}>{@name}</span>
    """
  end

  def hidden_class(%{"label_override" => false}), do: "sr-only"
  def hidden_class(_field), do: nil
end
