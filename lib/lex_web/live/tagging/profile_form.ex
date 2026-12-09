defmodule LexWeb.Live.Tagging.ProfileForm do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias Lex.Topics.Tagging
  alias LexWeb.Components.Combobox

  def build(topics, own_profile?) do
    {options_json, suggested_values_json} = topics |> combobox_options()
    dimensions = if own_profile?, do: Dimensions.all_for("membership"), else: []

    %{
      data: make_form(),
      dimensions: dimensions,
      options_json: options_json,
      own_profile?: own_profile?,
      suggested_values_json: suggested_values_json,
      topics: topics
    }
  end

  def with_params(form, params), do: %{form | data: make_form(params)}

  attr(:form, :map, required: true)
  attr(:mode, :atom, required: true)
  attr(:event_prefix, :string, required: true)
  attr(:class, :string, default: "")

  def render(assigns) do
    topic_id = assigns.form.data |> Phoenix.HTML.Form.input_value(:topic_id)
    topics = assigns.form.topics
    topic = topics |> Enum.find(&(&1.id == topic_id))

    assigns = assigns |> assign(topic: topic)

    ~H"""
    <.form
      class={[
        "space-y-4",
        @class
      ]}
      for={@form.data}
      id="profile-tagging-form"
      data-testid="profile-tagging-form"
      phx-change={@event_prefix <> "validate"}
      phx-submit={@event_prefix <> "save"}
    >
      <div class="max-w-64">
        <Combobox.field
          display_value={@topic && @topic.name}
          empty_message="No matching topic"
          field={@form.data[:topic_id]}
          id="profile-tagging-topic"
          label="Topic"
          options_json={@form.options_json}
          placeholder="Search topics"
          suggested_values_json={@form.suggested_values_json}
        />
      </div>

      <div id="profile-tagging-form-details-panel" class="relative space-y-4" phx-hook="AutoAnimate">
        <div
          :if={@topic}
          class={[
            "transition-[filter,opacity] duration-300",
            "saturate-100 opacity-100"
          ]}
        >
          <div class="space-y-2">
            <.dimension
              :for={dimension <- @form.dimensions}
              dimension={dimension}
              form={@form}
            />
          </div>

          <.input
            field={@form.data[:text]}
            label={if @form.own_profile?, do: "Notes", else: nil}
            placeholder={
              if @form.own_profile?, do: "Share a little more", else: "What would you like to say?"
            }
            phx-mounted={JS.focus()}
            type="textarea"
          />
        </div>

        <div
          :if={@topic}
          class="flex gap-2"
        >
          <button
            :if={@mode == :edit_tagging}
            type="button"
            class="btn btn-sm hover:btn-error btn-soft"
            data-testid="assessment-remove"
            phx-click={@event_prefix <> "remove"}
            phx-value-topic-id={@topic.id}
            data-confirm={
              if @form.own_profile?,
                do: ~s(Remove your assessment about "#{@topic.name}"?),
                else: ~s(Remove your endorsement about "#{@topic.name}"?)
            }
          >
            Remove
          </button>

          <button
            type="submit"
            class="btn btn-sm btn-info ml-auto"
            disabled={is_nil(@topic)}
            phx-disable-with="Saving..."
          >
            <%= if @form.own_profile? do %>
              <span :if={@mode == :add_tagging}>Add topic</span>
              <span :if={@mode == :edit_tagging}>Update</span>
            <% else %>
              <span :if={@mode == :add_tagging}>Endorse</span>
              <span :if={@mode == :edit_tagging}>Update</span>
            <% end %>
          </button>
        </div>
      </div>
    </.form>
    """
  end

  attr(:dimension, :map, required: true)
  attr(:form, :map, required: true)

  defp dimension(assigns) do
    ~H"""
    <div>
      <label
        for={@form.data[@dimension.field].id}
        class="flex items-center justify-between gap-4 text-sm"
      >
        <span>{@dimension.label}</span>
      </label>

      <input
        id={@form.data[@dimension.field].id}
        name={@form.data[@dimension.field].name}
        value={@form.data[@dimension.field].value}
        type="range"
        min="0"
        max={@dimension.max}
        step="1"
        class="range range-xs w-full"
        style={"color: #{@dimension.color}"}
      />
    </div>
    """
  end

  defp make_form(params \\ %{})

  defp make_form(%Tagging{} = tagging) do
    tagging.dimensions
    |> Map.put("text", tagging.text || "")
    |> Map.put("topic_id", tagging.topic_id)
    |> make_form()
  end

  defp make_form(params) when is_map(params) do
    params =
      %{
        "interest" => "0",
        "experience" => "0",
        "text" => "",
        "topic_id" => ""
      }
      |> Map.merge(params)

    params |> to_form(as: :tagging)
  end

  defp combobox_options(topics) do
    options = topics |> Enum.map(&%{label: &1.name, value: &1.id})
    suggested_values = options |> Enum.map(& &1.value) |> Enum.take(8)

    {Jason.encode!(options), Jason.encode!(suggested_values)}
  end
end
