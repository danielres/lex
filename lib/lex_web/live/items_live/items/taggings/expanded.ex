defmodule LexWeb.ItemsLive.Items.Taggings.Expanded do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias LexWeb.ItemsLive.Items.Taggings
  alias LexWeb.ItemsLive.Items.Taggings.Form
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Router.Path

  attr :data, :map, required: true
  attr :scope, Lex.Scope, required: true

  def render(assigns) do
    ~H"""
    <section class="space-y-8" data-testid="item-taggings">
      <Form.render :if={@data.form} form={@data.form} />

      <Components.cards>
        <Components.card :for={group <- @data.groups} id={"item-topic-#{group.topic.id}"}>
          <:title>
            <.link class="clickable" navigate={Path.to(@scope, group.topic)}>{group.topic.name}</.link>
          </:title>

          <Components.member_rows>
            <Components.member_row
              :for={tagging <- group.taggings}
              scope={@scope}
              author={@data.authors[tagging.tagged_by_membership_id]}
            >
              <:action_buttons :if={
                is_nil(@data.form) and tagging.tagged_by_membership_id == @scope.membership.id
              }>
                <Layouts.action_button
                  icon="hero-pencil-mini"
                  phx-click={Taggings.event("edit")}
                  phx-value-id={tagging.id}
                  data-testid="item-tagging-edit"
                  title="Edit relevancy"
                />
              </:action_buttons>

              <Components.dimension
                class="w-24 h-2 mt-1"
                dimension={relevancy()}
                level={tagging.dimensions["relevancy"]}
                show_value?={false}
              />
            </Components.member_row>
          </Components.member_rows>
        </Components.card>
      </Components.cards>
    </section>
    """
  end

  defp relevancy, do: Dimensions.get!("item", "relevancy")
end
