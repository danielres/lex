defmodule LexWeb.Live.Tagging.Components do
  use LexWeb, :html

  alias Lex.Accounts.MemberProfile
  alias Lex.Topics.Dimensions
  alias LexWeb.Components.Avatar
  alias LexWeb.Components.Dropdown
  alias LexWeb.Live.Components
  alias LexWeb.Router.Path

  def cards(assigns) do
    ~H"""
    <div id="taggings-list" class="space-y-1 relative" phx-hook="AutoAnimate">
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr :id, :string, required: true
  slot :title, required: true
  slot :action_buttons
  slot :inner_block, required: true

  def card(assigns) do
    ~H"""
    <div id={@id} class="p-4 bg-card">
      <div class="flex items-start gap-3 ">
        <span class="small-caps font-bold leading-none grow">{render_slot(@title)}</span>
        <div class="-mt-1 -mr-1">{render_slot(@action_buttons)}</div>
      </div>
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr :dimensions, :list, required: true
  attr :levels, :map, required: true
  attr :text, :string, default: nil

  def assessment(assigns) do
    ~H"""
    <div class="flex flex-wrap gap-x-4 gap-y-2 mt-1">
      <%= for definition <- @dimensions do %>
        <% level = Map.get(@levels, definition.key, 0) %>
        <.dimension :if={level > 0} dimension={definition} level={level} />
      <% end %>
    </div>

    <Components.text_preview :if={@text} class="text-sm opacity-80 mt-2" text={@text} />
    """
  end

  slot :inner_block, required: true

  def member_rows(assigns) do
    ~H"""
    <div class="space-y-0">
      <%!-- <h3 class="small-caps opacity-80 flex items-center gap-2"> --%>
      <%!--   <span>Endorsements</span> --%>
      <%!--   <span class="border-t grow h-0 border-base-content/20" /> --%>
      <%!-- </h3> --%>
      {render_slot(@inner_block)}
    </div>
    """
  end

  slot :action_buttons
  attr :endorsement, :map, required: true
  attr :scope, :map, required: true
  attr :author, :map
  attr :dimensions, :list, default: []

  def endorsement(assigns) do
    assigns = assigns |> assign_new(:author, fn -> assigns.endorsement.tagged_by_membership end)

    ~H"""
    <.member_row author={@author} scope={@scope}>
      <:action_buttons>{render_slot(@action_buttons)}</:action_buttons>
      <.assessment
        :if={Enum.any?(@dimensions, &(Map.get(@endorsement.dimensions, &1.key, 0) > 0))}
        dimensions={@dimensions}
        levels={@endorsement.dimensions}
      />
      <blockquote>
        <Components.text_preview
          :if={@endorsement.text}
          class="text-sm leading-tight mt-0 opacity-50 ml-2 border-base-content/20 pl-2"
          text={@endorsement.text}
        />
      </blockquote>
    </.member_row>
    """
  end

  attr :author, :map, required: true
  attr :scope, :map, required: true
  slot :action_buttons
  slot :inner_block, required: true

  def member_row(assigns) do
    ~H"""
    <div class="flex gap-3 border-base-content/20 pt-3">
      <%!-- <.link :if={@author} class="clickable" navigate={Path.to(@scope, @author)}> --%>
      <%!--   <Avatar.render class="clickable" for={@author} /> --%>
      <%!-- </.link> --%>
      <Avatar.neutral :if={!@author} />

      <div class="grow">
        <div class="text-xs flex leading-none">
          <.link
            :if={@author}
            class="clickable"
            navigate={Path.to(@scope, @author)}
          >
            {@author |> MemberProfile.label()}
          </.link>
          <span :if={!@author}>A member</span>

          <div class="ml-auto h-0">{render_slot(@action_buttons)}</div>
        </div>

        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  attr :dimension, :map, required: true
  attr :level, :any, required: true
  attr :class, :any, default: "w-24 h-2"

  attr :show_value?, :boolean, default: true

  def dimension(assigns) do
    ~H"""
    <div
      class={[
        "stacked",
        @show_value? && "tooltip",
        @class
      ]}
      style={"--tt-bg:#{@dimension.color}"}
    >
      <div
        class="rounded-sm h-full w-full opacity-40"
        style={"background-color: #{@dimension.color}"}
      />
      <div
        class="rounded-sm h-full transition-[width] duration-1000 "
        style={"background-color: #{@dimension.color}; width: #{100/@dimension.max*@level}%"}
      />
      <div :if={@show_value?} class="tooltip-content">
        <span class="font-bold">{@dimension.label}:</span> {format_level(@level)}/{@dimension.max}
      </div>
    </div>
    """
  end

  defp format_level(level) when level == trunc(level), do: trunc(level)
  defp format_level(level), do: level

  attr(:dimension, :map, required: true)
  attr(:field, Phoenix.HTML.FormField, required: true)
  attr(:minimum, :integer, default: 0)

  def rating_input(assigns) do
    ~H"""
    <div>
      <label for={@field.id} class="label">
        {@dimension.label}
      </label>

      <input
        id={@field.id}
        name={@field.name}
        value={@field.value}
        type="range"
        min={@minimum}
        max={@dimension.max}
        step="1"
        class="range range-xs w-full"
        style={"color: #{@dimension.color}"}
      />
    </div>
    """
  end

  attr :alpha_label, :string, default: "Topic name"
  attr :id, :string, default: "taggings-sort-controls"
  attr :sorting, :map, required: true
  attr :taggings, :list, required: true

  def sort_controls_dropdown(assigns) do
    ~H"""
    <Dropdown.render
      content_class="dropdown-end"
      id={@id}
    >
      <div class="btn btn-sm btn-ghost btn-circle hover:btn-info clickable">
        <.icon name="hero-chevron-up-down-micro"  />
      </div>

      <:content>
        <Dropdown.wrapper class="mt-2">
          <.sort_controls
            :if={@taggings != []}
            alpha_label={@alpha_label}
            event="variant:taggings:sort"
            sorting={@sorting}
          />
        </Dropdown.wrapper>
      </:content>
    </Dropdown.render>
    """
  end

  attr :alpha_label, :string, required: true
  attr :event, :string, required: true
  attr :sorting, :map, required: true

  def sort_controls(assigns) do
    ~H"""
    <h3 class="small-caps">Sort by</h3>

    <ul class="grid gap-2">
      <li>
        <.sorting_button
          phx-click={@event}
          phx-value-by="interest"
        >
          <.direction value={direction(@sorting, :interest)} />
          <.sort_dimension dimension="interest" />
          <span class="text-sm opacity-80">Interest</span>
        </.sorting_button>
      </li>

      <li>
        <.sorting_button
          phx-click={@event}
          phx-value-by="experience"
        >
          <.direction value={direction(@sorting, :experience)} />
          <.sort_dimension dimension="experience" />
          <span class="text-sm opacity-80">Experience</span>
        </.sorting_button>
      </li>

      <li>
        <.sorting_button
          phx-click={@event}
          phx-value-by="alpha"
        >
          <.direction value={direction(@sorting, :alpha)} />

          <div class={[
            "size-4 rounded-full",
            "flex items-center justify-center",
            "text-xs font-semibold"
          ]}>
            Aa
          </div>
          <span class="text-sm opacity-80">{@alpha_label}</span>
        </.sorting_button>
      </li>
    </ul>
    """
  end

  attr :rest, :global
  slot :inner_block, required: true

  defp sorting_button(assigns) do
    ~H"""
    <button
      type="button"
      class="flex gap-2 items-center cursor-pointer clickable"
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  attr :value, :atom

  defp direction(assigns) do
    ~H"""
    <span class="size-4 flex items-center justify-center">
      <.icon :if={@value == :asc} name="hero-chevron-down-micro" />
      <.icon :if={@value == :desc} name="hero-chevron-up-micro" />
    </span>
    """
  end

  defp sort_dimension(assigns) do
    ~H"""
    <div
      class="mx-0.5 size-3 rounded-full"
      style={"background: #{Dimensions.get!("membership", @dimension).color}"}
    />
    """
  end

  defp direction(%{by: by, direction: direction}, by), do: direction
  defp direction(_sorting, _by), do: nil

  def combobox_options(topics) do
    options = topics |> Enum.map(&%{label: &1.name, value: &1.id})
    suggested_values = options |> Enum.map(& &1.value) |> Enum.take(8)

    {Jason.encode!(options), Jason.encode!(suggested_values)}
  end
end
