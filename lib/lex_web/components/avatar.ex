defmodule LexWeb.Components.Avatar do
  use LexWeb, :html

  alias Lex.Accounts.Membership
  alias Lex.Accounts.User

  attr :user, :map, required: true
  attr :class, :string, default: ""
  attr :size, :string, default: "md"

  def render(assigns) do
    {display_name, hue} = appearance(assigns.user)
    initials = String.slice(display_name, 0..1)

    color =
      "oklch(var(--collaboration-color-lightness) var(--collaboration-color-chroma) #{hue}deg)"

    assigns =
      assigns
      |> assign(initials: initials)
      |> assign(color: color)

    ~H"""
    <.frame class={@class} size={@size} style={"background: #{@color}"}>
      {@initials}
    </.frame>
    """
  end

  attr :class, :string, default: ""
  attr :content_class, :string, default: ""
  attr :size, :string, default: "md"
  attr :style, :string, default: nil
  slot :inner_block, required: true

  def frame(assigns) do
    size_class =
      case assigns.size do
        "xl" -> "size-14"
        "lg" -> "size-10"
        "md" -> "size-6"
      end

    assigns = assign(assigns, :size_class, size_class)

    ~H"""
    <div class={[
      "avatar",
      "border-base-300",
      @class
    ]}>
      <div
        class={[
          @size_class,
          "rounded-full",
          "flex items-center justify-center",
          "text-[0.7rem] font-bold small-caps text-white",
          @content_class
        ]}
        style={@style}
      >
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  defp appearance(%Membership{display_name: name, user: %User{} = user}) do
    {name || user.display_name, user.hue}
  end

  defp appearance(%{display_name: name, hue: hue}), do: {name, hue}
end
