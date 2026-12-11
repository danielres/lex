defmodule Lex.Items.SchemaTest do
  use ExUnit.Case, async: true

  alias Lex.Items.{Schema, Presets}

  test "presets round-trip through the schema validator" do
    for preset <- Presets.all() do
      assert {:ok, ^preset} = preset |> Schema.to_json() |> Schema.parse(preset["id"])
    end
  end

  test "schemas reject unknown properties, fields, and automation outputs" do
    contact = Presets.fetch("contact") |> Schema.payload()
    video = Presets.fetch("video") |> Schema.payload()

    assert {:error, _message} = Schema.validate(Map.put(contact, "extra", true), nil)

    assert {:error, _message} =
             Schema.validate(Map.put(contact, "view", [%{"field" => "unknown"}]), nil)

    rule = %{
      "on_paste" => "url",
      "action" => "random_string",
      "map_outputs" => %{"unknown" => "title"}
    }

    assert {:error, _message} =
             Schema.validate(Map.update!(video, "automations", &(&1 ++ [rule])), nil)
  end

  test "a create layout must let the user provide the title" do
    contact = Presets.fetch("contact") |> Schema.payload()
    create = [[%{"field" => "title", "readonly" => true}]]

    assert {:error, message} = Schema.validate(Map.put(contact, "create", create), nil)
    assert message =~ "title"
  end
end
