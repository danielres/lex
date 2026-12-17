defmodule LexWeb.Live.Tagging.ProfileForm do
  use LexWeb, :html

  alias Lex.Topics.Dimensions
  alias Lex.Topics.Tagging
  alias LexWeb.Components.Combobox
  alias LexWeb.Live.Tagging.Components

  def build(topics, own_profile?) do
    {options_json, suggested_values_json} = Components.combobox_options(topics)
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
            <Components.rating_input
              :for={dimension <- @form.dimensions}
              dimension={dimension}
              field={@form.data[dimension.field]}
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
end
