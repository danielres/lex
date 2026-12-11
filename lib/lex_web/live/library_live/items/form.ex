defmodule LexWeb.LibraryLive.Items.Form do
  use LexWeb, :live_view

  alias Lex.Library.Automations
  alias Lex.Library.DataFetcher
  alias LexWeb.LibraryLive.Items.FieldValue
  alias LexWeb.LibraryLive.Items.Form.Automation
  alias LexWeb.LibraryLive.Items.MediaEmbed
  alias LexWeb.LibraryLive.Types.Definition

  def mount(socket) do
    timezone = (get_connect_params(socket) || %{})["tz"] || "Etc/UTC"
    assign(socket, item_form: %{timezone: timezone, lookup: nil})
  end

  def open(socket, type, original) do
    values = if original, do: Automation.restore_preview(original, type), else: %{}

    socket
    |> clear_lookup()
    |> put_form(type: type, values: values, errors: %{}, step: 0)
  end

  def close(socket) do
    socket
    |> clear_lookup()
    |> put_form(type: nil, values: %{}, errors: %{}, step: 0)
  end

  def change(socket, params) do
    %{type: type, step: step, values: values, lookup: lookup} = socket.assigns.item_form

    values =
      type
      |> Definition.form_steps(item_layout(socket.assigns.mode), values["provider"])
      |> Enum.at(step)
      |> Enum.reduce(values, fn
        %{"embed" => _key}, values ->
          values

        %{"readonly" => true}, values ->
          values

        %{"key" => "title"}, values ->
          Map.merge(values, Map.take(params, ["title"]))

        %{"key" => key}, values ->
          fields = Map.merge(values["fields"] || %{}, Map.take(params["fields"] || %{}, [key]))
          Map.put(values, "fields", fields)
      end)

    socket =
      case lookup do
        %{field: field, url: url} ->
          if String.trim(values["fields"][field] || "") == url,
            do: socket,
            else: clear_lookup(socket)

        nil ->
          socket
      end

    put_form(socket, values: Automation.clear_changed_preview(values))
  end

  def previous_step(%{assigns: %{item_form: %{step: step}}} = socket) when step > 0 do
    put_form(socket, step: step - 1, errors: %{})
  end

  def previous_step(socket), do: socket

  def submit(
        %{assigns: %{item_form: %{lookup: %{status: :loading}}}} = socket,
        _params,
        _original
      ) do
    {:continue, socket}
  end

  def submit(socket, params, original) do
    socket = change(socket, params)
    %{type: type, step: step, values: draft} = socket.assigns.item_form
    {values, errors} = Definition.validate_item(type, draft)
    steps = Definition.form_steps(type, item_layout(socket.assigns.mode), draft["provider"])

    if step + 1 < length(steps) do
      errors = Map.take(errors, steps |> Enum.at(step) |> editable_field_keys())

      if errors == %{},
        do: {:continue, put_form(socket, step: step + 1, errors: %{})},
        else: {:continue, put_form(socket, errors: errors)}
    else
      {values, errors} =
        if original,
          do: update_values(original, draft, steps, values, errors),
          else: {values, errors}

      if errors == %{},
        do: {:ok, socket, type, values},
        else: {:continue, put_form(socket, errors: errors)}
    end
  end

  def paste(socket, id, field, url) do
    form = socket.assigns.item_form

    with %{"id" => ^id, "automations" => rules} <- form.type,
         raw_url when is_binary(raw_url) <- form.values["fields"][field],
         ^url <- String.trim(raw_url),
         true <- Definition.valid_url?(url) do
      rules
      |> Enum.filter(&(&1["on_paste"] == field))
      |> Enum.reduce(socket, &run_paste_rule(&2, &1, field, url))
    else
      _other -> socket
    end
  end

  def finish_lookup(
        %{assigns: %{item_form: %{lookup: %{status: :loading} = lookup} = form}} = socket,
        result
      ) do
    case result do
      {:ok, {:ok, %{provider: provider, values: values} = preview}} ->
        values = Automation.apply_preview(form.values, provider, values, lookup.field, lookup.url)
        status = if preview[:error], do: %{lookup | status: :failed}
        put_form(socket, values: values, lookup: status)

      _error ->
        values = Automation.apply_preview(form.values, "youtube", %{}, lookup.field, lookup.url)
        put_form(socket, values: values, lookup: %{lookup | status: :failed})
    end
  end

  def finish_lookup(socket, _result), do: socket

  attr :class, :string, default: ""
  attr :form, :map, required: true
  attr :mode, :atom, required: true
  attr :types, :list, required: true

  def render(assigns) do
    ~H"""
    <section class={@class}>
      <h2 class="text-xl font-semibold">
        {if @mode == :edit_item, do: "Edit item", else: "Add item"}
      </h2>

      <.form :if={@mode == :add_item} for={%{}} as={:item} phx-change="items:choose-type">
        <.input
          id="library-item-type"
          label="Type"
          name="item[type_id]"
          options={Enum.map(@types, &{&1["name"], &1["id"]})}
          type="select"
          value={@form.type["id"]}
        />
      </.form>

      <% steps = Definition.form_steps(@form.type, item_layout(@mode), @form.values["provider"]) %>
      <% step_fields = Enum.at(steps, @form.step) %>
      <% next? = @form.step + 1 < length(steps) %>
      <% paste_fields = MapSet.new(@form.type["automations"], & &1["on_paste"]) %>
      <.form
        id={"library-item-form-#{@form.type["id"]}-#{@form.step}"}
        for={%{}}
        as={:item}
        class="space-y-3"
        data-type-id={@form.type["id"]}
        phx-change="items:item-change"
        phx-submit="items:save-item"
        class="[&_textarea]:min-h-68 space-y-4"
      >
        <%= for field <- step_fields do %>
          <%= if key = field["embed"]["from"] do %>
            <MediaEmbed.render url={Definition.item_value(@form.values, key)} />
          <% else %>
            <% value = Definition.item_value(@form.values, field["key"]) %>
            <% readonly? = field["readonly"] == true %>
            <% hidden_label? = field["label_override"] == false %>
            <% id =
              if field["key"] == "title",
                do: "library-item-title",
                else: "library-field-#{field["key"]}" %>
            <label :if={hidden_label?} for={id} class="sr-only">{field["label"]}</label>
            <.input
              data-paste-field={
                if !readonly? and MapSet.member?(paste_fields, field["key"]),
                  do: field["key"]
              }
              disabled={readonly?}
              errors={List.wrap(@form.errors[field["key"]])}
              id={id}
              label={if !hidden_label?, do: field["label"]}
              name={
                if field["key"] == "title",
                  do: "item[title]",
                  else: "item[fields][#{field["key"]}]"
              }
              placeholder={field["placeholder"]}
              required={field["required"] == true and !readonly?}
              type={field_input_type(field["type"])}
              value={value}
            />
            <FieldValue.render
              :if={readonly? and field["type"] == "image" and value not in [nil, ""]}
              type="image"
              value={value}
            />
          <% end %>
        <% end %>

        <p
          :for={{_key, message} <- Map.drop(@form.errors, editable_field_keys(step_fields))}
          class="text-sm text-error"
          role="alert"
        >
          {message}
        </p>

        <p :if={match?(%{status: :loading}, @form.lookup)} class="text-sm" role="status">
          Fetching YouTube details…
        </p>
        <p :if={match?(%{status: :failed}, @form.lookup)} class="text-sm" role="status">
          Could not fetch YouTube details. You can enter them manually.
        </p>

        <div class="flex gap-2">
          <button
            :if={@form.step > 0}
            class="btn btn-ghost btn-sm"
            phx-click="items:item-back"
            type="button"
          >
            Back
          </button>
          <button
            class="btn btn-sm"
            disabled={match?(%{status: :loading}, @form.lookup)}
            type="submit"
          >
            {if next?, do: "Next", else: "Save item"}
          </button>
        </div>
      </.form>
    </section>
    """
  end

  defp run_paste_rule(socket, %{"action" => action} = rule, field, url) do
    if action == "data_fetcher" and DataFetcher.youtube_url?(url) do
      socket
      |> clear_lookup()
      |> put_form(lookup: %{field: field, url: url, status: :loading})
      |> start_async(:youtube_lookup, fn -> Automations.run(action, url) end)
    else
      form = socket.assigns.item_form

      case Automations.run(action, url) do
        {:ok, %{provider: provider, values: values}} ->
          put_form(socket,
            values: Automation.apply_preview(form.values, provider, values, field, url)
          )

        {:ok, outputs} ->
          values =
            Automation.apply_outputs(form.values, outputs, rule["map_outputs"], form.timezone)

          put_form(socket, values: values)

        :error ->
          socket
      end
    end
  end

  defp clear_lookup(socket) do
    socket =
      case socket.assigns.item_form.lookup do
        %{status: :loading} -> cancel_async(socket, :youtube_lookup)
        _other -> socket
      end

    put_form(socket, lookup: nil)
  end

  defp put_form(socket, updates), do: update(socket, :item_form, &Enum.into(updates, &1))

  defp item_layout(:add_item), do: "create"
  defp item_layout(:edit_item), do: "update"

  defp field_input_type("multiline_text"), do: "textarea"
  defp field_input_type("image"), do: "url"
  defp field_input_type(type), do: type

  defp editable_field_keys(fields),
    do: for(%{"key" => key} = field <- fields, field["readonly"] != true, do: key)

  defp update_values(original, draft, steps, values, errors) do
    edited_keys = steps |> List.flatten() |> editable_field_keys()

    changed_keys =
      for {key, value} <- draft["fields"], value != original["fields"][key], do: key

    keys = edited_keys ++ changed_keys
    keys = if draft["title"] != original["title"], do: ["title" | keys], else: keys
    existing_fields = Map.take(draft["fields"], Map.keys(original["fields"]))

    values =
      values
      |> Map.take(["provider", "fields" | keys])
      |> Map.update!("fields", &Map.merge(existing_fields, Map.take(&1, keys)))

    {values, Map.take(errors, keys)}
  end
end
