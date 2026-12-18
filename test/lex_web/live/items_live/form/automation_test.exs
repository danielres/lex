defmodule LexWeb.ItemsLive.Form.AutomationTest do
  use ExUnit.Case, async: true

  alias Lex.Items.Schema
  alias LexWeb.ItemsLive.Form.Automation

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

    assert Automation.clear_changed_location(original, original, type) == original
    url = "https://maps.google.com/?q=Berlin"
    changed = put_in(original, ["fields", "url"], url)
    draft = Automation.clear_changed_location(changed, original, type)
    assert draft["fields"]["address"] == ""
    assert Schema.embed_url(type, draft, "url") == url

    outputs = %{"title" => "Berlin", "address" => "New address"}
    mapping = Schema.data_fetcher(type)["map_outputs"]
    updated = Automation.prefill(draft, outputs, mapping, "url", url)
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
    prefilled = Automation.prefill(draft, outputs, mapping, "url", draft["fields"]["url"])

    assert prefilled["title"] == "My title"
    assert prefilled["fields"]["description"] == "My notes"
    assert prefilled["fields"]["creator"] == "Example channel"
    refute Map.has_key?(prefilled["fields"], "duration")

    changed = put_in(prefilled, ["fields", "url"], "https://example.com/second")
    assert Automation.clear_changed_preview(changed)["fields"]["creator"] == ""

    edited = put_in(changed, ["fields", "creator"], "My creator")
    assert Automation.clear_changed_preview(edited)["fields"]["creator"] == "My creator"
  end
end
