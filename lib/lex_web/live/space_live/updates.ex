defmodule LexWeb.SpaceLive.Updates do
  use LexWeb, :live_view
  use LiveDelegate, path: [:updates]

  alias Lex.Accounts.Membership
  alias Lex.Updates
  alias LexWeb.Router.Path
  alias Utils.Time

  def on_mount(_params, _session, socket) do
    scope = socket.assigns.scope
    updates = scope |> Updates.recent()
    socket |> delegate_assign(updates)
  end

  attr :updates, :list, required: true
  attr :scope, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <p :if={@updates == []} class="text-sm opacity-70">No recent updates</p>
    <ul :if={@updates != []} class="divide-y divide-base-content/10">
      <li :for={entry <- @updates} class="py-2">
        <.entry entry={entry} scope={@scope} />
      </li>
    </ul>
    """
  end

  attr :entry, :map, required: true
  attr :scope, :map, required: true

  defp entry(assigns) do
    entry = assigns.entry

    assigns =
      assigns
      |> assign(:path, target_path(assigns.scope, entry))
      |> assign(:label, target_label(entry.target))

    ~H"""
    <div class={[
      "flex flex-wrap items-baseline gap-x-3",
      "opacity-80 hover:opacity-100 transition"
    ]}>
      <div>
        <%= case @entry.kind do %>
          <% :joined -> %>
            <.target path={@path} label={@label} /> joined the space
          <% :renamed -> %>
            <strong>{@entry.actor_name}</strong>
            renamed {@entry.before} to <.target path={@path} label={@entry.after} />
          <% kind -> %>
            <strong>{@entry.actor_name}</strong> {verb(kind)}
            <.target path={@path} label={@label} />
        <% end %>
      </div>
      <time datetime={DateTime.to_iso8601(@entry.at)} class="text-xs opacity-70">
        {@entry.at |> Time.relative()}
      </time>
    </div>

    """
  end

  attr :path, :string, default: nil
  attr :label, :string, required: true

  defp target(assigns) do
    ~H"""
    <.link :if={@path} navigate={@path} class="clickable font-medium">{@label}</.link>
    <span :if={!@path}>{@label}</span>
    """
  end

  defp target_path(scope, %{target: %Membership{status: :active, slug: slug} = target})
       when is_binary(slug),
       do: Path.to(scope, target)

  defp target_path(_scope, %{target: %Membership{}}), do: nil

  defp target_path(scope, %{target: target, revision: number}) when is_integer(number),
    do: Path.to(scope, target, number)

  defp target_path(scope, %{target: target}), do: Path.to(scope, target)

  defp target_label(%Membership{} = target), do: target |> Membership.label()
  defp target_label(%{name: name}), do: name

  defp verb(:created), do: "created"
  defp verb(:updated), do: "updated"
  defp verb(:restored), do: "restored a version of"
  defp verb(:invited), do: "invited"
end
