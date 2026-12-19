defmodule LexWeb.ItemsLive.Taggings.Form do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias LexWeb.Components.Combobox
  alias LexWeb.ItemsLive.Taggings
  alias LexWeb.Live.Tagging.Components

  def build(topics, params) do
    selected = Enum.find(topics, &(&1.id == params["topic_id"]))
    topic_id = if selected, do: selected.id, else: ""
    relevancy = params["relevancy"] || "1"
    {options, suggested} = Components.combobox_options(topics)

    %{tagging: nil, topics: topics, options: options, suggested: suggested}
    |> with_params(%{"topic_id" => topic_id, "relevancy" => relevancy})
  end

  def edit(tagging) do
    with_params(%{tagging: tagging}, %{"relevancy" => tagging.dimensions["relevancy"]})
  end

  def with_params(form, params), do: Map.put(form, :data, to_form(params, as: :tagging))

  def values(form, params) do
    topic_id = if form.tagging, do: form.tagging.topic_id, else: params["topic_id"]
    {topic_id, params["relevancy"]}
  end

  attr :form, :map, required: true

  def render(assigns) do
    ~H"""
    <.form
      for={@form.data}
      id="item-tagging-form"
      data-testid="item-tagging-form"
      class="space-y-2"
      phx-change={Taggings.event("change")}
      phx-submit={Taggings.event("save")}
    >
      <div :if={is_nil(@form.tagging)} class="max-w-64">
        <% selected = Enum.find(@form.topics, &(&1.id == @form.data[:topic_id].value)) %>
        <Combobox.field
          display_value={selected && selected.name}
          empty_message="No matching topic"
          field={@form.data[:topic_id]}
          id="item-tagging-topic"
          label="Select topic"
          options_json={@form.options}
          placeholder="Search topics"
          suggested_values_json={@form.suggested}
        />
      </div>

      <Components.rating_input dimension={relevancy()} field={@form.data[:relevancy]} minimum={1} />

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
          disabled={is_nil(@form.tagging) and @form.data[:topic_id].value in [nil, ""]}
        >
          Save
        </button>
      </div>
    </.form>
    """
  end

  defp relevancy, do: Dimensions.get!("item", "relevancy")
end
