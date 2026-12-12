defmodule LexWeb.ItemTypeLive.Editor do
  use LexWeb, :html

  attr :class, :string, default: ""
  attr :form, :map, required: true
  attr :heading, :string, required: true
  slot :inner_block

  def render(assigns) do
    ~H"""
    <section class={@class} data-testid="item-type-editor">
      <h2 class="text-xl font-semibold">{@heading}</h2>
      {render_slot(@inner_block)}

      <.form for={%{}} as={:type} class="space-y-3" phx-submit="save-type">
        <div class={[
          "[&_textarea]:font-mono",
          "[&_textarea]:leading-tight",
          "[&_textarea]:min-h-92"
        ]}>
          <.input
            errors={List.wrap(@form.error)}
            id="item-type-json"
            label="Type schema (JSON)"
            name="type[json]"
            required
            rows="12"
            spellcheck="false"
            type="textarea"
            value={@form.json}
          />
        </div>
        <button class="btn btn-sm" type="submit">Save type</button>
      </.form>
    </section>
    """
  end
end
