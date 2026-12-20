defmodule LexWeb.ItemsLive.Components.OtherFields do
  use LexWeb, :html

  alias LexWeb.ItemsLive.Components

  attr :fields, :map, required: true
  attr :remove_event, :string, default: nil
  slot :title, required: false

  def render(assigns) do
    fields =
      assigns.fields |> Enum.reject(fn {_key, value} -> value in [nil, ""] end) |> Enum.sort()

    assigns = assigns |> assign(entries: fields)

    ~H"""
    <section :if={@entries != []}>
      <h3 :if={@title != []}>
        {render_slot(@title)}
      </h3>

      <div
        class={
          [
            "space-y-4",
            # "border border-secondary",
            "bg-secondary/20",
            "rounded p-4",
            "*:opacity-80"
          ]
        }
        data-testid="item-other-fields"
      >
        <div :for={{key, value} <- @entries} class="flex items-start gap-2">
          <dl class="min-w-0 grow break-words">
            <dt class="small-caps">{key}</dt>
            <dd class="text-sm opacity-80">
              <Components.FieldValue.render label={key} type="multiline_text" value={value} />
            </dd>
          </dl>
          <button
            :if={@remove_event}
            type="button"
            class="btn btn-ghost btn-circle btn-sm hover:btn-error"
            aria-label={"Remove #{key}"}
            phx-click={@remove_event}
            phx-value-key={key}
            data-testid="item-remove-field"
          >
            <.icon name="hero-trash-mini" />
          </button>
        </div>
      </div>
    </section>
    """
  end
end
