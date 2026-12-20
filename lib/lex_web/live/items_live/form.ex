defmodule LexWeb.ItemsLive.Form do
  use LexWeb, :live_view
  use LiveDelegate, path: [:form]

  alias __MODULE__, as: This
  alias Lex.Items
  alias LexWeb.ItemsLive

  require Logger

  def on_mount(_params, _session, socket) do
    timezone = (get_connect_params(socket) || %{})["tz"] || "Etc/UTC"
    delegate_assign(socket, %This.Draft{timezone: timezone})
  end

  @impl true
  def handle_event("change-type", _params, %{assigns: %{mode: :edit_item}} = socket) do
    {:noreply, put_form(socket, choosing_type?: true)}
  end

  def handle_event(
        "choose-type",
        %{"item" => %{"type_id" => id}},
        %{assigns: %{mode: mode}} = socket
      )
      when mode in [:add_item, :edit_item] do
    case Items.find_type_schema(socket.assigns.types, id) do
      nil -> {:noreply, socket}
      type -> {:noreply, switch_type(socket, type)}
    end
  end

  def handle_event(_event, _params, %{assigns: %{form: %{type: nil}}} = socket),
    do: {:noreply, socket}

  def handle_event("remove-field", %{"key" => key}, %{assigns: %{mode: :edit_item}} = socket) do
    form = socket.assigns.form

    if Map.has_key?(This.Draft.other_fields(form), key) do
      {:noreply, put_form(socket, removals: [key | form.removals])}
    else
      {:noreply, socket}
    end
  end

  def handle_event("change", %{"item" => params}, %{assigns: %{mode: mode}} = socket)
      when is_map(params) and mode in [:add_item, :edit_item] do
    {:noreply, change(socket, params)}
  end

  def handle_event("back", _params, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    {:noreply, previous_step(socket)}
  end

  def handle_event("save", params, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    original = ItemsLive.to_entry(socket.assigns.item)

    case submit(socket, form_params(params), original) do
      {:continue, socket} -> {:noreply, socket}
      {:ok, socket, type, values} -> {:noreply, save(socket, type, values)}
    end
  end

  def handle_event(
        "delete",
        %{"id" => id},
        %{assigns: %{mode: :edit_item, item: %{id: id}}} = socket
      ) do
    {:noreply, delete(socket, id)}
  end

  def handle_event(
        "paste",
        %{"type_id" => id, "field" => field, "url" => url},
        %{assigns: %{mode: mode}} = socket
      )
      when mode in [:add_item, :edit_item] do
    {:noreply, paste(socket, id, field, url)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def open(socket, nil, original) do
    put_form(socket, type: nil, values: original, choosing_type?: true)
  end

  def open(socket, type, original) do
    socket
    |> clear_lookup()
    |> put_form(type: type, values: original || %{}, errors: %{}, step: 0)
  end

  defp switch_type(socket, type) do
    socket = clear_lookup(socket)
    delegate_assign(socket, This.Draft.switch_type(socket.assigns.form, type))
  end

  def refresh_type(%{assigns: %{form: %{type: nil}}} = socket), do: socket

  def refresh_type(socket) do
    form = socket.assigns.form
    types = socket.assigns.types
    type = Items.find_type_schema(types, form.type["id"])

    cond do
      is_nil(type) or type == form.type ->
        socket

      Map.delete(type, "name") == Map.delete(form.type, "name") ->
        put_form(socket, type: type)

      true ->
        socket
        |> switch_type(type)
        |> Toast.put_toast(:info, "This item type changed. Review your entries before saving.")
    end
  end

  def reset(socket) do
    socket
    |> clear_lookup()
    |> delegate_assign(%This.Draft{timezone: socket.assigns.form.timezone})
  end

  defp delete(socket, id) do
    scope = socket.assigns.scope
    item = socket.assigns.item

    case Ash.destroy(item, scope: scope) do
      :ok ->
        ItemsLive.deleted(socket, id)

      {:error, error} ->
        Logger.error("Could not delete item: #{Exception.format_banner(:error, error)}")
        Toast.put_toast(socket, :error, "Could not delete the item.")
    end
  end

  defp save(socket, type, values) do
    scope = socket.assigns.scope
    item = socket.assigns.item
    attrs = Map.take(values, ["title", "fields"])

    result =
      case item do
        %Items.Item{} ->
          attrs = update_attributes(socket.assigns.form, item, attrs)
          Ash.update(item, attrs, scope: scope)

        nil ->
          Items.create(type["id"], attrs, scope)
      end

    case result do
      {:ok, item} ->
        ItemsLive.saved(socket, item)

      {:error, %Ash.Error.Invalid{errors: [%Ash.Error.Changes.StaleRecord{} | _]}} ->
        Toast.put_toast(
          socket,
          :error,
          "This item has changed. Copy your edits, then reopen the editor for the latest version."
        )

      {:error, error} ->
        Logger.error("Could not save item: #{Exception.format_banner(:error, error)}")
        Toast.put_toast(socket, :error, "Could not save the item.")
    end
  end

  defp update_attributes(form, item, attrs) do
    removals = Enum.filter(form.removals, &Map.has_key?(item.fields, &1))
    attrs = Map.put(attrs, "remove_fields", removals)

    if This.Draft.converting?(form), do: Map.put(attrs, "type_key", form.type["id"]), else: attrs
  end

  defp form_params(%{"item" => params}) when is_map(params), do: params
  defp form_params(_params), do: %{}

  defp change(socket, params) do
    form = socket.assigns.form
    values = This.Draft.change(form, params)

    socket =
      case form.lookup do
        %{field: field, url: url} ->
          if String.trim(values["fields"][field] || "") == url,
            do: socket,
            else: clear_lookup(socket)

        nil ->
          socket
      end

    put_form(socket, values: values)
  end

  defp previous_step(%{assigns: %{form: %{step: step}}} = socket) when step > 0 do
    put_form(socket, step: step - 1, errors: %{})
  end

  defp previous_step(socket), do: socket

  defp submit(
         %{assigns: %{form: %{lookup: %{}}}} = socket,
         _params,
         _original
       ) do
    {:continue, socket}
  end

  defp submit(socket, params, original) do
    socket = change(socket, params)
    form = socket.assigns.form

    case This.Draft.submit(form, original, socket.assigns.types) do
      {:continue, draft} -> {:continue, delegate_assign(socket, draft)}
      {:ok, values} -> {:ok, socket, form.type, values}
    end
  end

  defp paste(socket, id, field, url) do
    form = socket.assigns.form
    scope = socket.assigns.scope
    step_fields = This.Draft.current_fields(form)

    with %{"id" => ^id} <- form.type,
         true <- field in This.Draft.editable_field_keys(step_fields),
         raw_url when is_binary(raw_url) <- form.values["fields"][field],
         ^url <- String.trim(raw_url),
         true <- Items.Schema.valid_url?(url) do
      scope
      |> Items.paste_rules(id, field)
      |> Enum.reduce(socket, &run_paste_rule(&2, &1, field, url))
    else
      _other -> socket
    end
  end

  def finish_lookup(
        %{assigns: %{form: %{lookup: %{} = lookup} = form}} = socket,
        result
      ) do
    case result do
      {:ok, {:ok, result}} ->
        values =
          This.Automation.apply_outputs(
            form.values,
            result,
            lookup.mapping,
            form.timezone,
            :prefill
          )

        put_form(socket, values: values, lookup: nil)

      _error ->
        socket
        |> put_form(lookup: nil)
        |> Toast.put_toast(
          :error,
          "Could not fetch details. You can enter them manually."
        )
    end
  end

  def finish_lookup(socket, _result), do: socket

  attr :can_author?, :boolean, required: true
  attr :class, :string, default: ""
  attr :form, :map, required: true
  attr :mode, :atom, required: true
  attr :types, :list, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <section class={@class} data-testid="item-editor">
      <.form
        :if={@mode == :add_item or @form.choosing_type?}
        data-testid="item-type-selector"
        for={%{}}
        as={:item}
        phx-change={delegate_event("choose-type")}
      >
        <.input
          id="item-type"
          label="Type"
          name="item[type_id]"
          options={Enum.map(@types, &{&1["name"], &1["id"]})}
          prompt={if is_nil(@form.type), do: "Choose a type"}
          type="select"
          value={@form.type["id"]}
        />
      </.form>

      <.item_fields :if={@form.type} form={@form} mode={@mode} can_author?={@can_author?} />
    </section>
    """
  end

  attr :form, :map, required: true
  attr :mode, :atom, required: true
  attr :can_author?, :boolean, required: true

  defp item_fields(assigns) do
    ~H"""
    <% step_fields = This.Draft.current_fields(@form) %>
    <% next? = This.Draft.next_step?(@form) %>
    <% paste_fields = MapSet.new(@form.type["automations"], & &1["on_paste"]) %>
    <.form
      id={"item-form-#{@form.type["id"]}-#{@form.step}"}
      for={%{}}
      as={:item}
      data-type-id={@form.type["id"]}
      data-testid="item-form"
      phx-change={delegate_event("change")}
      phx-submit={delegate_event("save")}
      class="space-y-4"
    >
      <%= for entry <- step_fields do %>
        <%= case entry do %>
          <% {:embed, key} -> %>
            <ItemsLive.Components.MediaEmbed.render url={
              Items.Schema.embed_url(@form.type, @form.values, key)
            } />
          <% %Items.Schema.Field{} = field -> %>
            <This.Field.render field={field} form={@form} paste_fields={paste_fields} />
        <% end %>
      <% end %>

      <ItemsLive.Components.OtherFields.render
        :if={@mode == :edit_item}
        fields={This.Draft.other_fields(@form)}
        remove_event={delegate_event("remove-field")}
      >
        <:title>
          <span class="label">Other</span>
          <span class="text-xs opacity-60">(leftover from type conversion)</span>
        </:title>
      </ItemsLive.Components.OtherFields.render>

      <p
        :for={{_key, message} <- Map.drop(@form.errors, This.Draft.editable_field_keys(step_fields))}
        class="text-sm text-error"
        role="alert"
      >
        {message}
      </p>

      <p :if={not is_nil(@form.lookup)} class="text-sm" role="status">
        Fetching details…
      </p>

      <div class="flex flex-wrap gap-2">
        <button
          :if={@form.step > 0}
          class="btn btn-ghost btn-sm"
          phx-click={delegate_event("back")}
          type="button"
        >
          Back
        </button>

        <button
          :if={@mode == :edit_item and not next? and @can_author?}
          class="btn btn-error btn-sm"
          data-confirm="Delete this item?"
          phx-click={delegate_event("delete")}
          phx-value-id={@form.values["id"]}
          type="button"
        >
          Delete item
        </button>

        <div class="ml-auto flex gap-2">
          <button
            :if={@mode == :edit_item and not @form.choosing_type?}
            class="btn btn-ghost btn-sm hover:btn-secondary"
            type="button"
            phx-click={delegate_event("change-type")}
            data-testid="item-change-type"
          >
            Change type
          </button>
          <button
            class="btn btn-sm btn-info"
            disabled={not is_nil(@form.lookup)}
            type="submit"
          >
            {if next?, do: "Next", else: "Save"}
          </button>
        </div>
      </div>
    </.form>
    """
  end

  defp run_paste_rule(socket, %{"action" => "data_fetcher", "map_outputs" => mapping}, field, url) do
    socket
    |> clear_lookup()
    |> put_form(lookup: %{field: field, url: url, mapping: mapping})
    |> start_async(:data_fetcher_lookup, fn ->
      Items.Automations.run("data_fetcher", url, mapping)
    end)
  end

  defp run_paste_rule(socket, %{"action" => action, "map_outputs" => mapping}, _field, url) do
    form = socket.assigns.form

    case Items.Automations.run(action, url) do
      {:ok, result} ->
        values =
          This.Automation.apply_outputs(form.values, result, mapping, form.timezone, :overwrite)

        put_form(socket, values: values)

      :error ->
        socket
    end
  end

  defp clear_lookup(socket) do
    socket =
      case socket.assigns.form.lookup do
        %{} -> cancel_async(socket, :data_fetcher_lookup)
        _other -> socket
      end

    put_form(socket, lookup: nil)
  end

  defp put_form(socket, updates) do
    delegate_assign(socket, struct!(socket.assigns.form, updates))
  end
end
