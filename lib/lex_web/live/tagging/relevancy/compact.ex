defmodule LexWeb.Live.Tagging.Relevancy.Compact do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias LexWeb.Live.Tagging
  alias LexWeb.Router.Path

  attr :groups, :list, required: true
  attr :scope, Lex.Scope, required: true

  def render(assigns) do
    ~H"""
    <div class="max-sm:overflow-x-auto py-3" id="relevancy-compact">
      <div class="flex sm:flex-wrap gap-x-4 sm:gap-x-8 gap-y-1.5 mr-10">
        <.link
          :for={group <- @groups}
          class="clickable shrink-0 w-22 sm:w-28 max-w-full pb-1 flex flex-col text-[12px]"
          navigate={Path.to(@scope, group.topic)}
          title={group.topic.name}
        >
          <span class="truncate font-semibold clickable uppercase">{group.topic.name}</span>
          <Tagging.Components.dimension
            dimension={Dimensions.relevancy()}
            level={group.average_relevancy}
            show_value?={false}
            class="w-full h-1"
          />
        </.link>
      </div>
    </div>
    """
  end
end
