defmodule Lex.Items.Schema.Field do
  @moduledoc "A field resolved for a specific item layout."

  @enforce_keys [:key, :label, :type]
  defstruct [
    :key,
    :label,
    :type,
    :placeholder,
    suggestions: [],
    required?: false,
    readonly?: false,
    label_hidden?: false
  ]

  def resolve(field, entry) do
    label = entry["label"]

    %__MODULE__{
      key: field["key"],
      label: label || field["label"],
      type: field["type"],
      placeholder: field["placeholder"],
      suggestions: Map.get(field, "suggestions", []),
      required?: field["required"] == true,
      readonly?: field["readonly"] == true or entry["readonly"] == true,
      label_hidden?: label == false
    }
  end
end
