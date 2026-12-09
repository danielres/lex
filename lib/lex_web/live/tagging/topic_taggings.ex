defmodule LexWeb.Live.Tagging.TopicTaggings do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias LexWeb.Components.Avatar
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Router.Path

  attr :member_taggings, :list, required: true
  attr :scope, Lex.Scope, required: true

  def render(assigns) do
    assigns = assigns |> assign(dimensions: Dimensions.all_for("membership"))

    ~H"""
    <Components.cards>
      <Components.card :for={group <- @member_taggings} id={"tagged_members-#{group.id}"}>
        <:title>
          <.link
            class="clickable flex gap-3 items-center"
            navigate={Path.to(@scope, group.tagged_membership)}
          >
            <Avatar.render for={group.tagged_membership} />
            {group.tagged_membership.display_name}
          </.link>
        </:title>

        <Components.assessment
          :if={group.self_assessment}
          dimensions={@dimensions}
          levels={group.self_assessment.dimensions}
          text={group.self_assessment.text}
        />

        <Components.endorsements :if={group.endorsements != []}>
          <Components.endorsement
            :for={endorsement <- group.endorsements}
            endorsement={endorsement}
            scope={@scope}
          />
        </Components.endorsements>
      </Components.card>
    </Components.cards>
    """
  end
end
