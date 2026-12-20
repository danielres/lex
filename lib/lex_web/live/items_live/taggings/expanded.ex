defmodule LexWeb.ItemsLive.Taggings.Expanded do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias Lex.Topics.Tagging
  alias LexWeb.ItemsLive.Taggings
  alias LexWeb.Live.Tagging.Components

  attr :groups, :list, required: true
  attr :form, :map, required: true
  attr :authors, :map, required: true
  attr :scope, Lex.Scope, required: true

  def render(assigns) do
    assigns = assign(assigns, :can_rate?, Ash.can?({Tagging, :tag_item}, assigns.scope))

    ~H"""
    <section id="item-taggings-expanded" data-testid="item-taggings">
      <Components.cards>
        <Components.card :for={group <- @groups} id={"item-topic-#{group.topic.id}"}>
          <:title>
            <%= if @can_rate? do %>
              <button
                type="button"
                class={[
                  "clickable group",
                  "w-full",
                  "flex gap-2 items-center justify-between"
                ]}
                phx-click={Taggings.event("rate")}
                phx-value-topic_id={group.topic.id}
                data-testid="item-tagging-rate"
              >
                <span>{group.topic.name}</span>
                <.icon name="hero-pencil-micro" />
              </button>
            <% else %>
              {group.topic.name}
            <% end %>
          </:title>

          <div
            id={"item-topic-body-#{group.topic.id}"}
            class="relative"
            phx-hook="AutoAnimate"
            data-testid={"item-topic-body-#{group.topic.id}"}
          >
            <%= if @form && @form.origin_topic_id == group.topic.id do %>
              <Taggings.Form.render form={@form} show_picker?={false} />
            <% else %>
              <Components.member_rows>
                <Components.member_row
                  :for={tagging <- group.taggings}
                  scope={@scope}
                  author={@authors[tagging.tagged_by_membership_id]}
                >
                  <Components.dimension
                    class="w-24 h-2 mt-1"
                    dimension={relevancy()}
                    level={tagging.dimensions["relevancy"]}
                    show_value?={false}
                  />
                </Components.member_row>
              </Components.member_rows>
            <% end %>
          </div>
        </Components.card>
      </Components.cards>
    </section>
    """
  end

  defp relevancy, do: Dimensions.get!("item", "relevancy")
end
