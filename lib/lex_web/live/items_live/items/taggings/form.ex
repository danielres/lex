defmodule LexWeb.ItemsLive.Items.Taggings.Form do
  use LexWeb, :html
  use LiveDelegate, path: [:items, :taggings]

  alias Lex.Topics.Dimensions
  alias LexWeb.Components.Combobox
  alias LexWeb.Live.Tagging.Components

  attr :form, :map, required: true

  def render(assigns) do
    ~H"""
    <.form
      for={@form.data}
      id="item-tagging-form"
      class="space-y-2"
      phx-change={delegate_event("change")}
      phx-submit={delegate_event("save")}
    >
      <% selected = Enum.find(@form.topics, &(&1.id == @form.data[:topic_id].value)) %>

      <div :if={is_nil(@form.tagging)} class="max-w-64">
        <Combobox.field
          display_value={selected && selected.name}
          empty_message="No matching topic"
          field={@form.data[:topic_id]}
          id="item-tagging-topic"
          label="Topic"
          options_json={@form.options}
          placeholder="Search topics"
          suggested_values_json={@form.suggested}
        />
      </div>

      <Components.rating_input dimension={relevancy()} field={@form.data[:relevancy]} minimum={1} />

      <div class="flex gap-2">
        <button
          :if={@form.tagging}
          type="button"
          class="btn btn-sm btn-soft hover:btn-error"
          phx-click={delegate_event("remove")}
          data-testid="item-tagging-remove"
          data-confirm="Remove your rating?"
        >
          Remove rating
        </button>

        <button
          type="button"
          class="btn btn-sm btn-ghost ml-auto"
          phx-click={delegate_event("cancel")}
        >Cancel</button>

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
