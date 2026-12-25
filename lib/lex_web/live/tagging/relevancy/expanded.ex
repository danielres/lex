defmodule LexWeb.Live.Tagging.Relevancy.Expanded do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias LexWeb.Live.Tagging

  attr :groups, :list, required: true
  attr :form, :map, required: true
  attr :authors, :map, required: true
  attr :can_rate?, :boolean, required: true
  attr :scope, Lex.Scope, required: true

  def render(assigns) do
    ~H"""
    <section id="relevancy-expanded" data-testid="relevancy-expanded">
      <Tagging.Components.cards>
        <Tagging.Components.card :for={group <- @groups} id={"relevancy-topic-#{group.topic.id}"}>
          <:title>
            <%= if @can_rate? do %>
              <button
                type="button"
                class={[
                  "clickable group",
                  "w-full",
                  "flex gap-2 items-center justify-between"
                ]}
                phx-click={Tagging.Relevancy.event("rate")}
                phx-value-topic_id={group.topic.id}
                data-testid="relevancy-rate"
              >
                <span>{group.topic.name}</span>
                <.icon name="hero-pencil-micro" />
              </button>
            <% else %>
              {group.topic.name}
            <% end %>
          </:title>

          <div
            id={"relevancy-topic-body-#{group.topic.id}"}
            class="relative"
            phx-hook="AutoAnimate"
            data-testid={"relevancy-topic-body-#{group.topic.id}"}
          >
            <%= if @form && @form.fixed_topic_id == group.topic.id do %>
              <Tagging.Relevancy.Form.render form={@form} show_picker?={false} />
            <% else %>
              <Tagging.Components.member_rows>
                <Tagging.Components.member_row
                  :for={tagging <- group.taggings}
                  scope={@scope}
                  author={@authors[tagging.tagged_by_membership_id]}
                >
                  <Tagging.Components.dimension
                    class="w-24 h-2 mt-1"
                    dimension={Dimensions.relevancy()}
                    level={tagging.dimensions["relevancy"]}
                    show_value?={false}
                  />
                </Tagging.Components.member_row>
              </Tagging.Components.member_rows>
            <% end %>
          </div>
        </Tagging.Components.card>
      </Tagging.Components.cards>
    </section>
    """
  end
end
