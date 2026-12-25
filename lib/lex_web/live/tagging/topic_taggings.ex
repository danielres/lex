defmodule LexWeb.Live.Tagging.TopicTaggings do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias LexWeb.Components.Avatar
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Router.Path

  attr :pages, :list, required: true
  attr :scope, Lex.Scope, required: true

  def pages(assigns) do
    ~H"""
    <ul>
      <li :for={group <- @pages}>
        <.link
          class="clickable flex items-center gap-4 py-1"
          patch={Path.to(@scope, group.page)}
        >
          <Components.dimension
            dimension={Dimensions.relevancy()}
            level={group.average_relevancy}
            class="w-24 h-2 shrink-0"
            show_value?={false}
          />
          <span class="truncate text-sm">{group.page.name}</span>
        </.link>
      </li>
    </ul>
    """
  end

  attr :members, :list, required: true
  attr :scope, Lex.Scope, required: true

  def members(assigns) do
    assigns = assigns |> assign(dimensions: Dimensions.all_for("membership"))

    ~H"""
    <Components.cards>
      <Components.card :for={group <- @members} id={"tagged_members-#{group.id}"}>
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

        <Components.member_rows :if={group.endorsements != []}>
          <Components.endorsement
            :for={endorsement <- group.endorsements}
            endorsement={endorsement}
            scope={@scope}
          />
        </Components.member_rows>
      </Components.card>
    </Components.cards>
    """
  end
end
