defmodule LexWeb.ItemsLive.Taggings.Form do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias LexWeb.Components.Combobox
  alias LexWeb.ItemsLive.Taggings
  alias LexWeb.Live.Tagging.Components

  def build(fixed_topic_id \\ nil, tagging \\ nil) do
    relevancy = if tagging, do: tagging.dimensions["relevancy"], else: "1"

    %{fixed_topic_id: fixed_topic_id, tagging: tagging}
    |> with_params(%{"relevancy" => relevancy})
  end

  def with_topics(form, topics) do
    params = form.data.params
    selected = Enum.find(topics, &(&1.id == params["topic_id"]))
    topic_id = if selected, do: selected.id, else: ""
    {options, suggested} = Components.combobox_options(topics)

    form
    |> Map.merge(%{topics: topics, options: options, suggested: suggested})
    |> with_params(Map.put(params, "topic_id", topic_id))
  end

  def with_params(form, params), do: Map.put(form, :data, to_form(params, as: :tagging))

  def values(form, params) do
    topic_id = form.fixed_topic_id || params["topic_id"]
    {topic_id, params["relevancy"]}
  end

  attr :form, :map, required: true
  attr :show_picker?, :boolean, default: true

  def render(assigns) do
    form = assigns.form
    show_picker? = assigns.show_picker?
    selected = if show_picker?, do: Enum.find(form.topics, &(&1.id == form.data[:topic_id].value))
    needs_topic? = show_picker? and is_nil(selected)
    assigns = assign(assigns, selected: selected, needs_topic?: needs_topic?)

    ~H"""
    <.form
      for={@form.data}
      id="item-tagging-form"
      data-testid="item-tagging-form"
      class="space-y-2"
      phx-change={Taggings.event("change")}
      phx-submit={Taggings.event("save")}
    >
      <div :if={@show_picker?} class="max-w-64">
        <Combobox.field
          display_value={@selected && @selected.name}
          empty_message="No matching topic"
          field={@form.data[:topic_id]}
          id="item-tagging-topic"
          testid="item-tagging-picker"
          label="Select topic"
          options_json={@form.options}
          placeholder="Search topics"
          suggested_values_json={@form.suggested}
        />
      </div>

      <div
        inert={@needs_topic?}
        class={[
          "transition",
          @needs_topic? && "saturate-0 opacity-50"
        ]}
      >
        <Components.rating_input
          dimension={relevancy()}
          field={@form.data[:relevancy]}
          minimum={1}
        />
      </div>

      <div class="flex gap-4">
        <button
          :if={@form.tagging}
          type="button"
          class="btn btn-sm btn-ghost hover:btn-error clickable"
          phx-click={Taggings.event("remove")}
          data-testid="item-tagging-remove"
          data-confirm="Remove your rating?"
        >
          Remove
        </button>

        <button
          type="button"
          class="btn btn-sm btn-ghost clickable ml-auto"
          data-testid="item-tagging-cancel"
          phx-click={Taggings.event("cancel")}
        >
          Cancel
        </button>

        <button
          type="submit"
          class="btn btn-sm btn-info"
          disabled={@needs_topic?}
        >
          Save
        </button>
      </div>
    </.form>
    """
  end

  defp relevancy, do: Dimensions.get!("item", "relevancy")
end
