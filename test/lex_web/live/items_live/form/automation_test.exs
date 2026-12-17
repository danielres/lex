defmodule LexWeb.ItemsLive.Form.AutomationTest do
  use ExUnit.Case, async: true

  alias LexWeb.ItemsLive.Form.Automation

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
