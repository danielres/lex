defmodule LexWeb.ItemsLive.Form.Draft do
  alias Lex.Items.Schema

  defstruct [
    :type,
    :lookup,
    :timezone,
    choosing_type?: false,
    removals: [],
    values: %{},
    errors: %{},
    step: 0
  ]

  def steps(form), do: Schema.form_steps(form.type, item_layout(form))
  def current_fields(form), do: Enum.at(steps(form), form.step)

  def next_step?(form) do
    case form.type[item_layout(form)] do
      nil -> false
      steps -> form.step + 1 < length(steps)
    end
  end

  def converting?(form) do
    original_type = form.values["type_id"]
    not is_nil(original_type) and original_type != form.type["id"]
  end

  defp item_layout(form) do
    if is_nil(form.values["id"]) or converting?(form), do: "create", else: "update"
  end

  def editable_field_keys(fields),
    do: for(%Schema.Field{key: key, readonly?: false} <- fields, do: key)
end
