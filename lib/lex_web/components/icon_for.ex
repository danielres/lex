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

  def name_for(%Topic{}), do: name_for("topics")
  def name_for(%Page{}), do: name_for("wiki")
  def name_for(%Membership{}), do: name_for("members")
  def name_for(%Item{}), do: name_for("items")

  def name_for("topics"), do: "hero-tag-micro"
  def name_for("wiki"), do: "hero-book-open-micro"
  def name_for("members"), do: "hero-user-micro"
  def name_for("items"), do: "hero-paper-clip-micro"
  def name_for("admin"), do: "hero-adjustments-horizontal-micro"
  def name_for("help"), do: "hero-question-mark-circle-micro"
  def name_for(_target), do: "hero-question-mark-circle-micro"
end
