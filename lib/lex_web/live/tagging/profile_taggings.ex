defmodule LexWeb.Live.Tagging.ProfileTaggings do
  use LexWeb, :html

  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Router.Path

  attr :taggings, :map, required: true
  attr :scope, Lex.Scope, required: true
  slot :assessment_actions
  slot :endorsement_actions

  def render(assigns) do
    ~H"""
    <Components.cards>
      <Components.card :for={group <- @taggings.groups} id={"profile-topic-#{group.topic.id}"}>
        <:title>
          <.link class="clickable" navigate={Path.to(@scope, group.topic)}>{group.topic.name}</.link>
        </:title>

        <:action_buttons :if={@assessment_actions != []}>
          {render_slot(@assessment_actions, group)}
        </:action_buttons>

        <Components.assessment
          :if={group.self_assessment}
          dimensions={@taggings.dimensions}
          levels={group.self_assessment.dimensions}
          text={group.self_assessment.text}
        />

        <Components.endorsements :if={group.endorsements != []}>
          <Components.endorsement
            :for={endorsement <- group.endorsements}
            endorsement={endorsement}
            author={@taggings.authors[endorsement.tagged_by_membership_id]}
            dimensions={@taggings.dimensions}
            scope={@scope}
          >
            <:action_buttons :if={@endorsement_actions != []}>
              {render_slot(@endorsement_actions, %{endorsement: endorsement, topic: group.topic})}
            </:action_buttons>
          </Components.endorsement>
        </Components.endorsements>
      </Components.card>
    </Components.cards>
    """
  end
end
