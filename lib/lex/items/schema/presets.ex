defmodule Lex.Items.Schema.Presets do
  alias Lex.Items.Schema

  @media ~S"""
  {
    "name": "Media",
    "automations": [
      {
        "on_paste": "url",
        "action": "data_fetcher",
        "map_outputs": {
          "title": "title",
          "description": "description",
          "thumbnail": "thumbnail",
          "address": "address",
          "channel": "channel",
          "artist": "artist",
          "duration": "duration"
        }
      }
    ],
    "fields": [
      {"key": "title", "label": "Title", "type": "text", "required": true},
      {"key": "thumbnail", "label": "Thumbnail", "type": "image", "readonly": true},
      {"key": "url", "label": "URL", "type": "url", "required": true, "placeholder": "Paste URL (YouTube, Google Maps, ...)"},
      {"key": "address", "label": "Address", "type": "multiline_text"},
      {"key": "channel", "label": "Channel", "type": "text"},
      {"key": "artist", "label": "Artist", "type": "text"},
      {"key": "duration", "label": "Duration", "type": "text"},
      {"key": "description", "label": "Description", "type": "multiline_text"}
    ],
    "create": [
      [
        {"field": "url"},
        {"field": "title", "readonly": true},
        {"field": "duration", "readonly": true}
      ],
      [
        {"field": "url", "readonly": true},
        {"field": "title"},
        {"field": "duration"},
        {"field": "thumbnail"},
        {"field": "address"},
        {"field": "channel"},
        {"field": "artist"},
        {"field": "description"}
      ]
    ],
    "update": [
      [
        {"field": "title"},
        {"field": "thumbnail"},
        {"field": "url", "readonly": true},
        {"field": "address"},
        {"field": "channel"},
        {"field": "artist"},
        {"field": "duration"},
        {"field": "description"}
      ]
    ],
    "view": [
      {"embed": {"source": "data_fetcher", "from": "url"}},
      {"field": "url", "label": false},
      {"field": "address"},
      {"field": "channel"},
      {"field": "artist"},
      {"field": "duration"},
      {"field": "description"}
    ]
  }
  """

  @video ~S"""
  {
    "name": "Video",
    "automations": [
      {
        "on_paste": "url",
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
      { "key": "url", "label": "URL", "type": "url", "required": true, "placeholder": "Paste a video URL (YouTube)" },
      {"key": "description", "label": "Description", "type": "multiline_text"},
      {"key": "channel", "label": "Channel", "type": "text"},
      {"key": "duration", "label": "Duration", "type": "text"},
      {"key": "thumbnail", "label": "Thumbnail", "type": "image", "readonly": true}
    ],
    "create": [
      [
        {"field": "url"},
        {"field": "title", "readonly": true},
        {"field": "duration", "readonly": true}
      ],
      [
        {"field": "url", "readonly": true},
        {"field": "title"},
        {"field": "duration"},
        {"field": "thumbnail"},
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
      {"field": "url", "label": false},
      {"field": "duration"},
      {"field": "channel"},
      {"field": "description"}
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

  @presets (for {id, json} <- [{"media", @media}, {"video", @video}, {"contact", @contact}] do
              {:ok, type} = Schema.parse(json, id)
              type
            end)

  def all, do: @presets
  def fetch(id), do: Enum.find(@presets, &(&1["id"] == id))
end
