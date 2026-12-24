defmodule LexWeb.Components.IconFor do
  use LexWeb, :html

  alias Lex.Accounts.Membership
  alias Lex.Items.Item
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  attr :target, :any, required: true
  attr :class, :string, default: ""

  def render(assigns) do
    ~H"""
    <.icon
      name={name_for(@target)}
      class={@class}
    />
    """
  end

  defp name_for(%Topic{}), do: name_for("topics")
  defp name_for(%Page{}), do: name_for("wiki")
  defp name_for(%Membership{}), do: name_for("members")
  defp name_for(%Item{}), do: name_for("items")

  defp name_for("topics"), do: "hero-tag-micro"
  defp name_for("wiki"), do: "hero-book-open-micro"
  defp name_for("members"), do: "hero-user-micro"
  defp name_for("items"), do: "hero-paper-clip-micro"
  defp name_for("admin"), do: "hero-adjustments-horizontal-micro"
  defp name_for("help"), do: "hero-question-mark-circle-micro"
  defp name_for(_target), do: "hero-question-mark-circle-micro"
end
