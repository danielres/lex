defmodule LexWeb.ItemsLive.Form.Field do
  use LexWeb, :html

  alias Lex.Items.Schema
  alias LexWeb.ItemsLive, as: View

  attr :automation?, :boolean, required: true
  attr :credit, :map, required: true
  attr :error, :string, required: true
  attr :field, Schema.Field, required: true
  attr :value, :string, required: true

  def render(%{field: %Schema.Field{type: "image", readonly?: true}} = assigns) do
    ~H"""
    <div :if={@value not in [nil, ""]}>
      <View.Components.FieldValue.render label={@field.label} type="image" value={@value} />
      <.attribution credit={@credit} />
    </div>
    """
  end

  def render(assigns) do
    {id, name} = input_attributes(assigns.field.key)
    assigns = assign(assigns, id: id, name: name)

    ~H"""
    <div
      class={[
        "[&_textarea]:field-sizing-content",
        "[&_textarea]:min-h-[3lh]",
        "[&_textarea]:max-h-96",
        "[&_textarea]:overflow-y-auto",
        @field.readonly? && "opacity-60 [&_*]:border-none"
      ]}
      inert={@field.readonly?}
    >
      <label :if={@field.label_hidden?} for={@id} class="sr-only">{@field.label}</label>
      <.input
        readonly={@field.readonly?}
        inert={@field.readonly?}
        errors={List.wrap(@error)}
        id={@id}
        label={if !@field.label_hidden?, do: @field.label}
        name={@name}
        phx-debounce={if @automation? and not @field.readonly?, do: "500"}
        placeholder={@field.placeholder}
        required={@field.required? and !@field.readonly?}
        type={field_input_type(@field.type)}
        value={@value}
      />
      <div :if={!@field.readonly? and @field.suggestions != []} class="flex flex-wrap gap-1 mt-1">
        <button
          :for={suggestion <- @field.suggestions}
          type="button"
          class={["btn btn-sm bg-base-300/30 clickable", @value == suggestion && "btn-active"]}
          aria-pressed={to_string(@value == suggestion)}
          phx-click={JS.dispatch("fill-input", to: "##{@id}", detail: %{value: suggestion})}
        >
          {suggestion}
        </button>
      </div>
      <.attribution credit={@credit} />
    </div>
    """
  end

  attr :credit, :map, required: true

  defp attribution(assigns) do
    ~H"""
    <p :if={@credit} class="text-xs">
      <a class="clickable" href={@credit.url} target="_blank" rel="noopener">
        {@credit.label}
      </a>
    </p>
    """
  end

  defp input_attributes("title"), do: {"item-title", "item[title]"}
  defp input_attributes(key), do: {"item-field-#{key}", "item[fields][#{key}]"}

  defp field_input_type("multiline_text"), do: "textarea"
  defp field_input_type("image"), do: "url"
  defp field_input_type(type), do: type
end
