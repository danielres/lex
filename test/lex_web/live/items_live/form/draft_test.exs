defmodule LexWeb.ItemsLive.Form.DraftTest do
  use ExUnit.Case, async: true

  alias Lex.Items.Schema.Presets
  alias LexWeb.ItemsLive.Form.Draft

  test "switching types preserves the draft but only submits declared fields" do
    contact = Presets.fetch("contact")
    values = %{"title" => "Alice", "fields" => %{"phone" => "123"}}
    draft = %Draft{type: contact, values: values}
    place = Draft.switch_type(draft, Presets.fetch("place"))
    assert Draft.switch_type(place, contact).values == values

    type =
      Map.update!(contact, "fields", &Enum.reject(&1, fn field -> field["key"] == "phone" end))

    assert {:ok, saved} = Draft.submit(Draft.switch_type(draft, type), nil, [])
    assert saved["title"] == "Alice"
    refute Map.has_key?(saved["fields"], "phone")
  end

  test "only undeclared fields can be marked for removal" do
    values = %{"fields" => %{"phone" => "123", "legacy" => "old"}}
    draft = %Draft{type: Presets.fetch("contact"), values: values}
    assert Draft.remove_field(draft, "phone") == draft
    removed = Draft.remove_field(draft, "legacy")
    assert Draft.other_fields(removed) == %{}
    assert removed.removals == ["legacy"]
    assert removed.values == values
  end

  test "video creation validates each step and preserves the readonly URL" do
    draft = %Draft{type: Presets.fetch("video")}
    assert {:continue, %{step: 0, errors: %{"url" => _}}} = Draft.submit(draft, nil, [])
    url = "https://youtu.be/eQxrcCr6UAc"
    first = Draft.change(draft, %{"fields" => %{"url" => url}})
    assert {:continue, second} = Draft.submit(first, nil, [])
    assert second.step == 1
    assert Draft.previous_step(second) == first
    assert Draft.previous_step(first) == first
    edited = Draft.change(second, %{"title" => "Video", "fields" => %{"url" => "ignored"}})

    assert {:ok, %{"fields" => %{"url" => ^url}}} =
             Draft.submit(edited, nil, [])
  end
end
