defmodule Lex.Items.SchemaTest do
  use ExUnit.Case, async: true

  alias Lex.Items.Schema
  alias Lex.Items.Schema.Field
  alias Lex.Items.Schema.Presets

  test "item detail fields exclude the title while previews can include it" do
    contact = Presets.fetch("contact")

    refute Enum.any?(
             Schema.presentation_fields(contact, "view"),
             &match?(%Field{key: "title"}, &1)
           )

    custom = Map.put(contact, "view", [%{"field" => "title"}, %{"field" => "email"}])
    assert [%Field{key: "email"}] = Schema.presentation_fields(custom, "view")
    assert [%Field{key: "title"}] = Schema.presentation_fields(custom, "preview")
  end

  test "layouts resolve label text and visibility before rendering" do
    type = %{
      "fields" => [
        %{"key" => "title", "label" => "Name"},
        %{"key" => "email", "label" => "Email"}
      ],
      "preview" => [%{"field" => "title"}, %{"field" => "email", "label" => "Contact"}],
      "update" => [[%{"field" => "email", "label" => false}]]
    }

    assert [
             %Field{label: "Name", label_hidden?: true},
             %Field{label: "Contact", label_hidden?: false}
           ] = Schema.presentation_fields(type, "preview")

    assert [%Field{label: "Email", label_hidden?: false}] =
             Schema.presentation_fields(type, "view")

    assert [[%Field{label: "Email", label_hidden?: true}]] = Schema.form_steps(type, "update")
  end

  test "malformed JSON surfaces the parser error" do
    json = ~s({"fields": [{"key": "title"},]})
    assert {:error, error} = Jason.decode(json)

    assert Schema.decode(json) == {:error, Exception.message(error)}
  end

  test "presets round-trip through the schema validator" do
    for preset <- Presets.all() do
      assert {:ok, ^preset} = preset |> Schema.to_json() |> Schema.parse(preset["id"])
    end
  end

  test "schemas reject unknown properties, fields, and automation outputs" do
    contact = Presets.fetch("contact") |> Schema.payload()
    video = Presets.fetch("video") |> Schema.payload()

    assert {:error, _message} = Schema.validate(Map.put(contact, "extra", true), nil)

    assert {:error, ~s(view references unknown field "unknown".)} =
             Schema.validate(Map.put(contact, "view", [%{"field" => "unknown"}]), nil)

    rule = %{
      "on_paste" => "url",
      "action" => "random_string",
      "map_outputs" => %{"unknown" => "title"}
    }

    assert {:error, _message} =
             Schema.validate(Map.update!(video, "automations", &(&1 ++ [rule])), nil)
  end

  test "schema errors name duplicate keys and explain the title requirement" do
    contact = Presets.fetch("contact") |> Schema.payload()
    [title | _fields] = contact["fields"]

    assert {:error, ~s(Field key "title" is declared twice.)} =
             Schema.validate(Map.update!(contact, "fields", &[title | &1]), nil)

    assert {:error, ~s(Declare the field "title" with "type": "text" and "required": true.)} =
             Schema.validate(Map.update!(contact, "fields", &tl/1), nil)
  end

  test "Data Fetcher mappings name unknown outputs and destinations and check type compatibility" do
    video = Presets.fetch("video") |> Schema.payload()

    validate_mapping = fn mapping ->
      [rule] = video["automations"]
      Schema.validate(%{video | "automations" => [%{rule | "map_outputs" => mapping}]}, nil)
    end

    assert {:error, message} = validate_mapping.(%{"channnel" => "channel"})
    assert message =~ ~s(Output "channnel" not recognized by data_fetcher.)

    assert message =~
             "Recognized keys: address, artist, channel, description, duration, thumbnail, title."

    assert {:error, ~s(data_fetcher maps "channel" to unknown field "creator".)} =
             validate_mapping.(%{"channel" => "creator"})

    assert {:error, message} = validate_mapping.(%{"thumbnail" => "channel"})

    assert message =~
             ~s(output "thumbnail" has type "image" and cannot fill "channel" of type "text")

    assert {:ok, _schema} =
             validate_mapping.(%{"thumbnail" => "thumbnail", "channel" => "description"})
  end

  test "embeds remain separate from resolved form fields" do
    type = %{
      "fields" => [
        %{
          "key" => "url",
          "type" => "url",
          "label" => "URL",
          "required" => true,
          "placeholder" => "Paste URL"
        }
      ],
      "update" => [
        [
          %{"embed" => %{"source" => "data_fetcher", "from" => "url"}},
          %{"field" => "url", "readonly" => true}
        ]
      ]
    }

    assert [
             [
               {:embed, "url"},
               %Field{key: "url", required?: true, readonly?: true, placeholder: "Paste URL"}
             ]
           ] = Schema.form_steps(type, "update")
  end

  test "a Video form resolves its explicit fields before any lookup" do
    video = Presets.fetch("video")
    [_url_step, details] = Schema.form_steps(video, "create")

    assert %Field{type: "text"} = Enum.find(details, &match?(%Field{key: "channel"}, &1))

    assert %Field{type: "image", readonly?: true} =
             Enum.find(details, &match?(%Field{key: "thumbnail"}, &1))
  end

  test "a create layout must let the user provide the title" do
    contact = Presets.fetch("contact") |> Schema.payload()
    create = [[%{"field" => "title", "readonly" => true}]]

    assert {:error, message} = Schema.validate(Map.put(contact, "create", create), nil)
    assert message =~ "title"
  end
end
