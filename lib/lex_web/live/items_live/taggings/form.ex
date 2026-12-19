defmodule LexWeb.ItemsLive.Taggings.Form do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias LexWeb.Components.Combobox
  alias LexWeb.ItemsLive.Taggings
  alias LexWeb.Live.Tagging.Components

  def build(topics, tagging, params) do
    params = params || initial_params(tagging)
    selected = Enum.find(topics, &(&1.id == params["topic_id"]))
    topic_id = if selected, do: selected.id, else: ""
    relevancy = params["relevancy"] || "1"
    {options, suggested} = Components.combobox_options(topics)

    %{tagging: tagging, topics: topics, options: options, suggested: suggested}
    |> with_params(%{"topic_id" => topic_id, "relevancy" => relevancy})
  end

  defp initial_params(nil), do: %{}

  defp initial_params(tagging) do
    %{"topic_id" => tagging.topic_id, "relevancy" => tagging.dimensions["relevancy"]}
  end

  def with_params(form, params), do: Map.put(form, :data, to_form(params, as: :tagging))

  attr :form, :map, required: true

  def render(assigns) do
    form = assigns.form
    selected = Enum.find(form.topics, &(&1.id == form.data[:topic_id].value))
    assigns = assign(assigns, selected: selected, needs_topic?: is_nil(selected))

    ~H"""
    <.form
      for={@form.data}
      id="item-tagging-form"
      data-testid="item-tagging-form"
      class="space-y-2"
      phx-change={Taggings.event("change")}
      phx-submit={Taggings.event("save")}
    >
      <div class="max-w-64">
        <Combobox.field
          display_value={@selected && @selected.name}
          empty_message="No matching topic"
          field={@form.data[:topic_id]}
          id="item-tagging-topic"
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
