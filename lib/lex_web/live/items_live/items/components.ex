defmodule LexWeb.ItemsLive.Items.Components do
  use LexWeb, :html

  attr :name, :string, required: true
  attr :class, :string, default: ""

  def type_name(assigns) do
    ~H"""
    <span class={["text-sm opacity-70 small-caps", @class]}>{@name}</span>
    """
  end
end
