defmodule LexWeb.Live.Tagging.TopicTaggings do
  use LexWeb, :html

  alias Lex.Items.Item
  alias Lex.Topics.Dimensions
  alias Lex.Wiki.Page
  alias LexWeb.Components.Avatar
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Router.Path

  attr :groups, :list, required: true
  attr :scope, Lex.Scope, required: true

  def relevancy_list(assigns) do
    ~H"""
    <ul>
      <li :for={group <- @groups}>
        <.link
          class="clickable flex items-center gap-4 py-1"
          {link_attrs(@scope, group.target)}
        >
          <Components.dimension
            dimension={Dimensions.relevancy()}
            level={group.average_relevancy}
            class="w-24 h-2 shrink-0"
            show_value?={true}
          />
          <span class="truncate text-sm">{group.title}</span>
        </.link>
      </li>
    </ul>
    """
  end

  defp link_attrs(scope, %Page{} = page), do: [patch: Path.to(scope, page)]
  defp link_attrs(scope, %Item{} = item), do: [navigate: Path.item(scope, item.id)]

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
