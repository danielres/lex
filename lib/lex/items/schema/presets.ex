defmodule Lex.Items.Schema.Presets do
  alias Lex.Items.Schema

  @video ~S"""
  {
    "name": "Video",
    "automations": [
      {
        "on_change": "url",
        "action": "data_fetcher",
        "map_outputs": {
          "title": "title",
          "description": "description",
          "channel": "channel",
          "duration": "duration",
          "thumbnail": "thumbnail"
        }
      }
    ],
    "fields": [
      {"key": "title", "label": "Title", "type": "text", "required": true},
      {"key": "url", "label": "URL", "type": "url", "required": true, "placeholder": "Paste a video URL (YouTube)"},
      {"key": "description", "label": "Description", "type": "multiline_text"},
      {"key": "channel", "label": "Channel", "type": "text"},
      {"key": "duration", "label": "Duration", "type": "text"},
      {"key": "thumbnail", "label": "Thumbnail", "type": "image", "readonly": true}
    ],
    "create": [
      [
        {"field": "url"},
        {"field": "title", "readonly": true},
        {"field": "thumbnail", "label": false}
      ],
      [
        {"field": "url", "readonly": true},
        {"field": "title"},
        {"field": "thumbnail", "label": false},
        {"field": "duration"},
        {"field": "channel"},
        {"field": "description"}
      ]
    ],
    "update": [
      [
        {"field": "title"},
        {"field": "url", "readonly": true},
        {"field": "duration"},
        {"field": "channel"},
        {"field": "description"},
        {"field": "thumbnail"}
      ]
    ],
    "preview": [
      {"field": "title"},
      {"field": "duration"}
    ],
    "view": [
      {"embed": {"source": "data_fetcher", "from": "url"}},
      {"field": "duration"},
      {"field": "channel"},
      {"field": "description"}
    ]
  }
  """

  @place ~S"""
  {
    "name": "Place",
    "automations": [
      {
        "on_change": "url",
        "action": "data_fetcher",
        "map_outputs": {
          "title": "title",
          "address": "address",
          "resolved_url": "resolved_url"
        }
      }
    ],
    "fields": [
      {"key": "title", "label": "Title", "type": "text", "required": true},
      {"key": "url", "label": "URL", "type": "url", "required": true, "placeholder": "Paste a Google Maps link"},
      {"key": "resolved_url", "label": "Expanded URL", "type": "url", "readonly": true},
      {"key": "address", "label": "Address", "type": "multiline_text"},
      {"key": "notes", "label": "Notes", "type": "multiline_text"}
    ],
    "create": [
      [
        {"field": "url"},
        {"field": "title", "readonly": true},
        {"embed": {"source": "data_fetcher", "from": "url"}}
      ],
      [
        {"field": "title"},
        {"embed": {"source": "data_fetcher", "from": "url"}},
        {"field": "address"},
        {"field": "notes"}
      ]
    ],
    "update": [
      [
        {"field": "url"},
        {"embed": {"source": "data_fetcher", "from": "url"}},
        {"field": "title"},
        {"field": "address"},
        {"field": "notes"}
      ]
    ],
    "preview": [
      {"field": "title"},
      {"field": "address"}
    ],
    "view": [
      {"field": "address"},
      {"field": "notes"},
      {"embed": {"source": "data_fetcher", "from": "url"}}
    ]
  }
  """

  @contact ~S"""
  {
    "name": "Contact",
    "fields": [
      {"key": "title", "label": "Name", "type": "text", "required": true},
      {"key": "address", "label": "Address", "type": "multiline_text"},
      {"key": "email", "label": "Email", "type": "text"},
      {"key": "phone", "label": "Phone", "type": "text"}
    ]
  }
  """

  @listing ~S"""
  {
    "name": "Listing",
    "fields": [
      {"key": "title", "label": "Title", "type": "text", "required": true},
      {
        "key": "listing_type",
        "label": "Listing type",
        "type": "text",
        "required": true,
        "suggestions": ["Free", "Sale", "Exchange", "Looking for"]
      },
      {"key": "price", "label": "Price", "type": "text", "placeholder": "€50, negotiable, €10/day…"},
      {"key": "description", "label": "Description", "type": "multiline_text"},
      {"key": "contact", "label": "Contact", "type": "text"}
    ],
    "preview": [
      {"field": "title"},
      {"field": "listing_type"},
      {"field": "price"}
    ]
  }
  """

  @presets (for {id, json} <- [
                  {"video", @video},
                  {"contact", @contact},
                  {"listing", @listing},
                  {"place", @place}
                ] do
              {:ok, type} = Schema.parse(json, id)
              type
            end)

  def all, do: @presets
  def fetch(id), do: Enum.find(@presets, &(&1["id"] == id))
end
