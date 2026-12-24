defmodule LexWeb.ItemsLive.Form.AutomationTest do
  use ExUnit.Case, async: true

  alias Lex.Items.Schema
  alias LexWeb.ItemsLive.Form
  alias LexWeb.ItemsLive.Form.Automation

  test "only changed source URLs trigger automations, once per source" do
    rule = %{"on_change" => "url"}
    type = %{"automations" => [rule, rule]}
    previous = %Form.Draft{type: type}
    url = "https://youtu.be/eQxrcCr6UAc"
    draft = %{previous | values: %{"fields" => %{"url" => url}}}
    assert Automation.changed_urls(previous, draft) == [{"url", url}]

    edited = %{draft | values: %{"title" => "Edited", "fields" => %{"url" => " #{url} "}}}
    assert Automation.changed_urls(draft, edited) == []
    assert Automation.changed_urls(draft, previous) == []
    assert Automation.changed_urls(draft, put_in(draft.values["fields"]["url"], "https://")) == []
  end

  test "renaming a type preserves the draft and tracks generated values across URL changes" do
    type = Schema.Presets.fetch("video")
    renamed = Map.put(type, "name", "Film")
    draft = %{"fields" => %{"url" => "https://example.org"}}
    result = %{values: %{"title" => "Generated"}, attributions: %{}}
    mapping = Schema.data_fetcher(type)["map_outputs"]
    values = Automation.apply_outputs(draft, result, mapping, "Etc/UTC", :prefill)
    form = %Form.Draft{type: type, values: values, step: 1}
    socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, form: form, types: [renamed]}}

    refreshed = Form.refresh_type(socket).assigns.form
    assert refreshed == %{form | type: renamed}

    changed = put_in(refreshed.values, ["fields", "url"], "https://example.com")
    cleared = Automation.clear_changed_outputs(changed, refreshed.values, refreshed.type)
    assert cleared["title"] == ""
  end

  test "attributions follow the applied output to its mapped field" do
    credit = %{label: "Source", url: "https://example.org"}
    result = %{values: %{"name" => "Alice"}, attributions: %{"name" => credit}}
    mapping = %{"name" => "creator"}
    draft = %{"fields" => %{"url" => "https://example.com"}}
    filled = Automation.apply_outputs(draft, result, mapping, "Etc/UTC", :prefill)
    assert Automation.attribution(filled, "creator") == credit
    refute Automation.attribution(filled, "name")

    manual = put_in(draft, ["fields", "creator"], "Bob")
    preserved = Automation.apply_outputs(manual, result, mapping, "Etc/UTC", :prefill)
    refute Automation.attribution(preserved, "creator")
    assert preserved["fields"]["creator"] == "Bob"

    changed = put_in(filled, ["fields", "url"], "https://example.org")
    cleared = Automation.clear_changed_outputs(changed, filled, type_with_mapping(mapping))
    refute Automation.attribution(cleared, "creator")
  end

  test "local automations can replace values and format timestamps" do
    for {action, output} <- [{"current_datetime", "timestamp"}, {"random_string", "value"}] do
      {:ok, result} = Lex.Items.Automations.run(action, "https://example.org")
      assert result.attributions == %{}
      draft = %{"title" => "Previous"}

      updated =
        Automation.apply_outputs(draft, result, %{output => "title"}, "Etc/UTC", :overwrite)

      assert is_binary(updated["title"])
      refute updated["title"] == "Previous"
    end
  end

  test "moving a place clears the old location and preserves the title and description" do
    type = Schema.Presets.fetch("place")

    original = %{
      "title" => "Home",
      "fields" => %{
        "url" => "https://maps.app.goo.gl/old",
        "resolved_url" => "https://maps.google.com/?q=Paris",
        "address" => "Old address",
        "description" => "My notes"
      }
    }

    assert Automation.clear_changed_outputs(original, original, type) == original
    url = "https://maps.google.com/?q=Berlin"
    changed = put_in(original, ["fields", "url"], url)
    draft = Automation.clear_changed_outputs(changed, original, type)
    assert draft["fields"]["address"] == ""
    assert Schema.embed_url(type, draft, "url") == url

    outputs = %{"title" => "Berlin", "address" => "New address"}
    mapping = Schema.data_fetcher(type)["map_outputs"]

    updated =
      Automation.apply_outputs(
        draft,
        %{values: outputs, attributions: %{}},
        mapping,
        "Etc/UTC",
        :prefill
      )

    assert updated["title"] == "Home"
    assert updated["fields"]["description"] == "My notes"
    assert updated["fields"]["address"] == "New address"
  end

  test "prefill applies mapped outputs and preserves manual values when the URL changes" do
    draft = %{
      "title" => "My title",
      "fields" => %{"url" => "https://example.com/first", "description" => "My notes"}
    }

    outputs = %{"title" => "Fetched title", "channel" => "Example channel", "duration" => "1:23"}
    mapping = %{"title" => "title", "channel" => "creator", "description" => "description"}

    prefilled =
      Automation.apply_outputs(
        draft,
        %{values: outputs, attributions: %{}},
        mapping,
        "Etc/UTC",
        :prefill
      )

    assert prefilled["title"] == "My title"
    assert prefilled["fields"]["description"] == "My notes"
    assert prefilled["fields"]["creator"] == "Example channel"
    refute Map.has_key?(prefilled["fields"], "duration")

    changed = put_in(prefilled, ["fields", "url"], "https://example.com/second")

    assert Automation.clear_changed_outputs(changed, prefilled, type_with_mapping(mapping))[
             "fields"
           ]["creator"] == ""

    edited = put_in(changed, ["fields", "creator"], "My creator")

    assert Automation.clear_changed_outputs(edited, prefilled, type_with_mapping(mapping))[
             "fields"
           ]["creator"] == "My creator"
  end

  test "a dependent output mapped to the source field preserves the new URL" do
    type = type_with_mapping(%{"resolved_url" => "url", "address" => "location"})
    previous = %{"fields" => %{"url" => "https://example.com/old", "location" => "Old address"}}
    changed = put_in(previous, ["fields", "url"], "https://example.com/new")

    draft = Automation.clear_changed_outputs(changed, previous, type)
    assert draft["fields"] == %{"url" => "https://example.com/new", "location" => ""}
  end

  defp type_with_mapping(mapping) do
    %{
      "automations" => [
        %{"action" => "data_fetcher", "on_change" => "url", "map_outputs" => mapping}
      ]
    }
  end
end
