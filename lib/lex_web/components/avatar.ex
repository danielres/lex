defmodule LexWeb.Components.Avatar do
  use LexWeb, :html

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Presence
  alias Lex.Accounts.User

  attr :for, :map, required: true
  attr :class, :string, default: ""
  attr :size, :string, default: "md"

  def render(%{for: %{former_number: number}} = assigns) when is_integer(number) do
    assigns |> neutral()
  end

  def render(assigns) do
    {display_name, hue} = assigns.for |> appearance()
    initials = display_name |> String.slice(0..1)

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
        "2xl" -> "size-18"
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

  attr :class, :string, default: ""
  attr :size, :string, default: "md"

  def neutral(assigns) do
    ~H"""
    <.frame class={@class} size={@size} content_class="bg-base-100 text-base-content/60">
      <.icon name="hero-user-solid" class="size-1/2" />
    </.frame>
    """
  end

  defp appearance(%Membership{hue: hue} = membership) when is_integer(hue) do
    {membership |> Membership.label(), hue}
  end

  defp appearance(%Membership{user: %User{hue: hue}} = membership) do
    {membership |> Membership.label(), hue}
  end

  defp appearance(%User{display_name: name, hue: hue}), do: {name, hue}
  defp appearance(%Presence{display_name: name, hue: hue}), do: {name, hue}

  defp appearance(%{display_name: name, hue: hue} = user) when not is_struct(user) do
    {name, hue}
  end
end
