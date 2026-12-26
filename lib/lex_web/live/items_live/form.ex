defmodule LexWeb.ItemsLive.Form do
  use LexWeb, :live_view
  use LiveDelegate, path: [:form]

  alias __MODULE__, as: This
  alias Lex.Items
  alias LexWeb.ItemsLive, as: View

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
        %{"id" => id},
        %{assigns: %{mode: mode}} = socket
      )
      when mode in [:add_item, :edit_item] do
    listed = View.Types.listed(socket.assigns.types, socket.assigns.visibility)

    current = socket.assigns.form.type

    case Items.find_type_schema(listed, id) do
      nil -> {:noreply, socket}
      ^current -> {:noreply, socket}
      type -> {:noreply, switch_type(socket, type)}
    end
  end

  def handle_event(_event, _params, %{assigns: %{form: %{type: nil}}} = socket),
    do: {:noreply, socket}

  def handle_event("remove-field", %{"key" => key}, %{assigns: %{mode: :edit_item}} = socket) do
    draft = This.Draft.remove_field(socket.assigns.form, key)
    {:noreply, delegate_assign(socket, draft)}
  end

  def handle_event("change", %{"item" => params}, %{assigns: %{mode: mode}} = socket)
      when is_map(params) and mode in [:add_item, :edit_item] do
    previous = socket.assigns.form
    socket = change(socket, params)
    changes = This.Automation.changed_urls(previous, socket.assigns.form)
    {:noreply, Enum.reduce(changes, socket, &run_automations/2)}
  end

  def handle_event("back", _params, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    draft = This.Draft.previous_step(socket.assigns.form)
    {:noreply, delegate_assign(socket, draft)}
  end

  def handle_event("save", _params, %{assigns: %{form: %{lookup: %{}}}} = socket),
    do: {:noreply, socket}

  def handle_event("save", params, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    socket = change(socket, form_params(params))
    original = View.to_entry(socket.assigns.item)
    draft = socket.assigns.form

    case This.Draft.submit(draft, original, socket.assigns.types) do
      {:continue, draft} -> {:noreply, delegate_assign(socket, draft)}
      {:ok, values} -> {:noreply, save(socket, values)}
    end
  end

  def handle_event(
        "delete",
        %{"id" => id},
        %{assigns: %{mode: :edit_item, item: %{id: id}}} = socket
      ) do
    {:noreply, delete(socket, id)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def open(socket, type, original) do
    socket
    |> clear_lookup()
    |> put_form(
      type: type,
      values: original || %{},
      choosing_type?: is_nil(type),
      errors: %{},
      step: 0
    )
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
        View.deleted(socket, id)

      {:error, error} ->
        Logger.error("Could not delete item: #{Exception.format_banner(:error, error)}")
        Toast.put_toast(socket, :error, "Could not delete the item.")
    end
  end

  defp save(socket, values) do
    scope = socket.assigns.scope
    item = socket.assigns.item
    draft = socket.assigns.form

    result =
      case item do
        %Items.Item{} ->
          attrs = update_attributes(draft, item, values)
          Ash.update(item, attrs, scope: scope)

        nil ->
          Items.create(draft.type["id"], values, scope)
      end

    case result do
      {:ok, item} ->
        View.saved(socket, item)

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
    draft = This.Draft.change(socket.assigns.form, params)
    socket = delegate_assign(socket, draft)

    case draft.lookup do
      nil ->
        socket

      %{field: field, url: url} ->
        current_url = String.trim(draft.values["fields"][field] || "")
        if current_url == url, do: socket, else: clear_lookup(socket)
    end
  end

  defp run_automations({field, url}, socket) do
    scope = socket.assigns.scope
    type_id = socket.assigns.form.type["id"]

    scope
    |> Items.change_rules(type_id, field, url)
    |> Enum.reduce(socket, &run_rule(&2, &1, field, url))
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
  attr :type_counts, :map, required: true
  attr :types, :list, required: true

  @impl true
  def render(assigns) do
    types = Enum.sort_by(assigns.types, &String.downcase(&1["name"]))
    key = assigns.form.type["id"]
    listed? = Enum.any?(assigns.types, &(&1["id"] == key))
    existing? = assigns.mode == :edit_item and not This.Draft.converting?(assigns.form)
    can_convert? = Enum.any?(assigns.types, &(&1["id"] != key))

    assigns =
      assign(assigns,
        types: types,
        selected_key: key,
        available?: listed? or existing?,
        can_convert?: can_convert?
      )

    ~H"""
    <section class={@class} data-testid="item-editor">
      <div
        :if={@mode == :add_item or @form.choosing_type?}
        class="flex flex-wrap gap-2"
        role="group"
        aria-label="Type"
        data-testid="item-type-selector"
      >
        <View.Components.type_button
          :for={type <- @types}
          active?={@selected_key == type["id"]}
          count={Map.get(@type_counts, type["id"], 0)}
          data-testid="item-type-option"
          phx-click={delegate_event("choose-type")}
          phx-value-id={type["id"]}
        >
          {type["name"]}
        </View.Components.type_button>
      </div>

      <p :if={@form.type && !@available?} role="alert">
        This type is no longer listed. Choose another type or cancel.
      </p>
      <.item_fields
        :if={@form.type && @available?}
        form={@form}
        mode={@mode}
        can_author?={@can_author?}
        can_convert?={@can_convert?}
      />
    </section>
    """
  end

  attr :form, :map, required: true
  attr :mode, :atom, required: true
  attr :can_author?, :boolean, required: true

  attr :can_convert?, :boolean, required: true

  defp item_fields(assigns) do
    ~H"""
    <% step_fields = This.Draft.current_fields(@form) %>
    <% next? = This.Draft.next_step?(@form) %>
    <% automation_fields = MapSet.new(@form.type["automations"], & &1["on_change"]) %>
    <.form
      id={"item-form-#{@form.type["id"]}-#{@form.step}"}
      for={%{}}
      as={:item}
      data-testid="item-form"
      phx-change={delegate_event("change")}
      phx-submit={delegate_event("save")}
      class="space-y-4"
    >
      <%= for entry <- step_fields do %>
        <%= case entry do %>
          <% {:embed, key} -> %>
            <View.Components.MediaEmbed.render url={
              Items.Schema.embed_url(@form.type, @form.values, key)
            } />
          <% %Items.Schema.Field{} = field -> %>
            <This.Field.render
              credit={This.Automation.attribution(@form.values, field.key)}
              error={@form.errors[field.key]}
              field={field}
              automation?={MapSet.member?(automation_fields, field.key)}
              value={Items.Schema.item_value(@form.values, field.key)}
            />
        <% end %>
      <% end %>

      <View.Components.OtherFields.render
        :if={@mode == :edit_item}
        fields={This.Draft.other_fields(@form)}
        remove_event={delegate_event("remove-field")}
      >
        <:title>
          <span class="label">Other</span>
          <span class="text-xs opacity-60">(leftover from type conversion)</span>
        </:title>
      </View.Components.OtherFields.render>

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
            :if={@mode == :edit_item and @can_convert? and not @form.choosing_type?}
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

  defp run_rule(socket, %{"action" => "data_fetcher", "map_outputs" => mapping}, field, url) do
    socket
    |> clear_lookup()
    |> put_form(lookup: %{field: field, url: url, mapping: mapping})
    |> start_async(:data_fetcher_lookup, fn ->
      Items.Automations.run("data_fetcher", url, mapping)
    end)
  end

  defp run_rule(socket, %{"action" => action, "map_outputs" => mapping}, _field, url) do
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
