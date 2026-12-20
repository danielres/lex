defmodule LexWeb.ItemsLive.Form.Field do
  use LexWeb, :html

  alias Lex.Items.Schema
  alias LexWeb.ItemsLive.Components
  alias LexWeb.ItemsLive.Form

  attr :field, Schema.Field, required: true
  attr :form, :map, required: true
  attr :paste_fields, :any, required: true

  def render(assigns) do
    ~H"""
    <% value = Schema.item_value(@form.values, @field.key) %>
    <% id =
      if @field.key == "title",
        do: "item-title",
        else: "item-field-#{@field.key}" %>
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
      <label :if={@field.label_hidden?} for={id} class="sr-only">{@field.label}</label>
      <.input
        readonly={@field.readonly?}
        inert={@field.readonly?}
        data-paste-field={
          if !@field.readonly? and MapSet.member?(@paste_fields, @field.key),
            do: @field.key
        }
        errors={List.wrap(@form.errors[@field.key])}
        id={id}
        label={if !@field.label_hidden?, do: @field.label}
        name={
          if @field.key == "title",
            do: "item[title]",
            else: "item[fields][#{@field.key}]"
        }
        placeholder={@field.placeholder}
        required={@field.required? and !@field.readonly?}
        type={field_input_type(@field.type)}
        value={value}
      />
      <.attribution credit={Form.Automation.attribution(@form.values, @field.key)} />
      <Components.FieldValue.render
        :if={@field.readonly? and @field.type == "image" and value not in [nil, ""]}
        label={@field.label}
        type="image"
        value={value}
      />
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

  defp field_input_type("multiline_text"), do: "textarea"
  defp field_input_type("image"), do: "url"
  defp field_input_type(type), do: type
end
