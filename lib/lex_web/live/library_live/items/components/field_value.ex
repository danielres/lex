defmodule LexWeb.LibraryLive.Items.Components.FieldValue do
  use LexWeb, :html

  alias LexWeb.LibraryLive.Types.Definition

  attr :type, :string, required: true
  attr :value, :any, required: true

  def render(%{type: "image", value: value} = assigns) when is_binary(value) do
    ~H"""
    <%= if String.starts_with?(@value, "https://") and Definition.valid_url?(@value) do %>
      <img
        src={@value}
        alt="Video thumbnail"
        class="max-h-64 max-w-full rounded"
        loading="lazy"
        referrerpolicy="no-referrer"
      />
    <% else %>
      <span>{@value}</span>
    <% end %>
    """
  end

  def render(%{type: "url", value: value} = assigns) when is_binary(value) do
    ~H"""
    <%= if Definition.valid_url?(@value) do %>
      <a href={@value} class="clickable" target="_BLANK">
        Open <.icon name="hero-arrow-top-right-on-square-mini" class="size-4" />
      </a>
    <% else %>
      <span>{@value}</span>
    <% end %>
    """
  end

  def render(%{type: "multiline_text"} = assigns) do
    ~H"""
    <span class="whitespace-pre-wrap">{@value}</span>
    """
  end

  def render(assigns) do
    ~H"""
    <span>{@value}</span>
    """
  end
end
