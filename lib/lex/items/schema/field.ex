defmodule Lex.Items.Schema.Field do
  @moduledoc "A field resolved for a specific item layout."

  @enforce_keys [:key, :label, :type]
  defstruct [
    :key,
    :label,
    :type,
    :placeholder,
    required?: false,
    readonly?: false,
    label_hidden?: false
  ]

  def resolve(field, entry, layout) do
    label = entry["label"]

    %__MODULE__{
      key: field["key"],
      label: label || field["label"],
      type: field["type"],
      placeholder: field["placeholder"],
      required?: field["required"] == true,
      readonly?: field["readonly"] == true or entry["readonly"] == true,
      label_hidden?: label == false or (is_nil(label) and layout == "preview")
    }
  end
end
