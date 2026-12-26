defmodule Lex.Items.SchemaTest do
  use ExUnit.Case, async: true

  alias Lex.Items.Schema

  test "listing suggestions allow custom terms and an optional price" do
    type = Schema.Presets.fetch("listing")
    [fields] = Schema.form_steps(type, "create")
    listing_type = Enum.find(fields, &(&1.key == "listing_type"))
    assert "Sale" in listing_type.suggestions

    assert Enum.map(Schema.presentation_fields(type, "preview"), & &1.key) ==
             ~w(title listing_type price)

    params = %{"title" => "Tent", "fields" => %{"listing_type" => "Available to borrow"}}
    {values, errors} = Schema.validate_item(type, params)
    assert errors == %{}
    assert values["fields"]["listing_type"] == "Available to borrow"
  end

  test "suggestions are distinct, nonblank strings on text fields only" do
    schema = Schema.payload(Schema.Presets.fetch("contact"))

    for {type, suggestions} <- [
          {"url", ["Sale"]},
          {"text", [" "]},
          {"text", ["Sale", "Sale"]},
          {"text", [1]}
        ] do
      field = %{
        "key" => "extra",
        "type" => type,
        "label" => "Extra",
        "suggestions" => suggestions
      }

      assert {:error, _} =
               Schema.validate(%{schema | "fields" => schema["fields"] ++ [field]}, nil)
    end
  end

  test "other fields exclude declared keys even when omitted from the view" do
    type = Schema.Presets.fetch("place")
    fields = %{"resolved_url" => "https://example.org", "notes" => "ok", "phone" => "123"}
    assert Schema.other_fields(type, fields) == %{"phone" => "123"}
  end

  test "item detail fields exclude the title while previews can include it" do
    contact = Schema.Presets.fetch("contact")

    refute Enum.any?(
             Schema.presentation_fields(contact, "view"),
             &match?(%Schema.Field{key: "title"}, &1)
           )

    custom = Map.put(contact, "view", [%{"field" => "title"}, %{"field" => "email"}])
    assert [%Schema.Field{key: "email"}] = Schema.presentation_fields(custom, "view")
    assert [%Schema.Field{key: "title"}] = Schema.presentation_fields(custom, "preview")
  end

  test "preview entries only select fields" do
    schema = Schema.payload(Schema.Presets.fetch("contact"))
    preview = [%{"field" => "email", "label" => "Contact"}]
    assert {:error, _} = Schema.validate(Map.put(schema, "preview", preview), nil)
  end

  test "layouts resolve label text and visibility before rendering" do
    type = %{
      "fields" => [
        %{"key" => "title", "label" => "Name"},
        %{"key" => "email", "label" => "Email"}
      ],
      "update" => [[%{"field" => "email", "label" => false}]]
    }

    assert [%Schema.Field{label: "Email", label_hidden?: false}] =
             Schema.presentation_fields(type, "view")

    assert [[%Schema.Field{label: "Email", label_hidden?: true}]] =
             Schema.form_steps(type, "update")
  end

  test "video URLs are editable in the creation layout only" do
    preset = Schema.Presets.fetch("video")
    [first | _] = Schema.form_steps(preset, "create")
    assert Enum.any?(first, &match?(%Schema.Field{key: "url", readonly?: false}, &1))

    [update] = Schema.form_steps(preset, "update")
    assert Enum.any?(update, &match?(%Schema.Field{key: "url", readonly?: true}, &1))
  end

  test "malformed JSON surfaces the parser error" do
    json = ~s({"fields": [{"key": "title"},]})
    assert {:error, error} = Jason.decode(json)

    assert Schema.decode(json) == {:error, Exception.message(error)}
  end

  test "schema JSON orders the sections and omits absent ones" do
    video = Schema.Presets.fetch("video")
    json = Schema.to_json(video)
    entries = Jason.decode!(json, objects: :ordered_objects)

    assert Enum.map(entries, &elem(&1, 0)) ==
             ~w(name fields automations create update preview view)

    blank = Jason.decode!(Schema.blank_json(), objects: :ordered_objects)
    assert Enum.map(blank, &elem(&1, 0)) == ~w(name fields)
  end

  test "presets round-trip through the schema validator" do
    for preset <- Schema.Presets.all() do
      assert {:ok, ^preset} = preset |> Schema.to_json() |> Schema.parse(preset["id"])
    end
  end

  test "schemas reject unknown properties, fields, and automation outputs" do
    contact = Schema.Presets.fetch("contact") |> Schema.payload()
    video = Schema.Presets.fetch("video") |> Schema.payload()

    assert {:error, _message} = Schema.validate(Map.put(contact, "extra", true), nil)

    assert {:error, ~s(view references unknown field "unknown".)} =
             Schema.validate(Map.put(contact, "view", [%{"field" => "unknown"}]), nil)

    rule = %{
      "on_change" => "url",
      "action" => "random_string",
      "map_outputs" => %{"unknown" => "title"}
    }

    assert {:error, _message} =
             Schema.validate(Map.update!(video, "automations", &(&1 ++ [rule])), nil)
  end

  test "schema errors name duplicate keys and explain the title requirement" do
    contact = Schema.Presets.fetch("contact") |> Schema.payload()
    [title | _fields] = contact["fields"]

    assert {:error, ~s(Field key "title" is declared twice.)} =
             Schema.validate(Map.update!(contact, "fields", &[title | &1]), nil)

    assert {:error, ~s(Declare the field "title" with "type": "text" and "required": true.)} =
             Schema.validate(Map.update!(contact, "fields", &tl/1), nil)
  end

  test "Data Fetcher mappings name unknown outputs and destinations and check type compatibility" do
    video = Schema.Presets.fetch("video") |> Schema.payload()

    validate_mapping = fn mapping ->
      [rule] = video["automations"]
      Schema.validate(%{video | "automations" => [%{rule | "map_outputs" => mapping}]}, nil)
    end

    assert {:error, message} = validate_mapping.(%{"channnel" => "channel"})
    assert message =~ ~s(Output "channnel" not recognized by data_fetcher.)

    assert message =~
             "Recognized keys: address, artist, channel, description, duration, resolved_url, thumbnail, title."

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
               %Schema.Field{
                 key: "url",
                 required?: true,
                 readonly?: true,
                 placeholder: "Paste URL"
               }
             ]
           ] = Schema.form_steps(type, "update")
  end

  test "a Video form resolves its explicit fields before any lookup" do
    video = Schema.Presets.fetch("video")
    [_url_step, details] = Schema.form_steps(video, "create")

    assert %Schema.Field{type: "text"} =
             Enum.find(details, &match?(%Schema.Field{key: "channel"}, &1))

    assert %Schema.Field{type: "image", readonly?: true} =
             Enum.find(details, &match?(%Schema.Field{key: "thumbnail"}, &1))
  end

  test "a create layout must let the user provide the title" do
    contact = Schema.Presets.fetch("contact") |> Schema.payload()
    create = [[%{"field" => "title", "readonly" => true}]]

    assert {:error, message} = Schema.validate(Map.put(contact, "create", create), nil)
    assert message =~ "title"
  end
end
