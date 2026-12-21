defmodule LexWeb.SpaceLive.Updates do
  use LexWeb, :live_view
  use LiveDelegate, path: [:updates]

  alias Lex.Accounts.MemberProfile
  alias Lex.Accounts.Membership
  alias Lex.Items.Item
  alias Lex.Topics.Topic
  alias Lex.Updates
  alias Lex.Wiki.Page
  alias LexWeb.Router.Path
  alias Utils.Time

  def on_mount(_params, _session, socket) do
    scope = socket.assigns.scope
    updates = scope |> Updates.recent()
    membership_ids = updates |> Enum.flat_map(& &1.credited_membership_ids) |> Enum.uniq()
    identities = scope |> MemberProfile.resolve_by_membership_ids(membership_ids)

    updates =
      Enum.map(updates, fn entry ->
        actors = Enum.flat_map(entry.credited_membership_ids, &List.wrap(identities[&1]))
        Map.put(entry, :actors, actors)
      end)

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
      "flex flex-wrap gap-x-3 items-baseline",
      "opacity-80 hover:opacity-100 transition",
      "group"
    ]}>
      <div class="flex flex-wrap gap-1.5 items-baseline">
        <.icon
          name={icon_name(@entry.target)}
          class="mr-1 self-center opacity-50 group-hover:opacity-80 transition"
        />
        <%= case @entry.kind do %>
          <% :joined -> %>
            <.actors identities={@entry.actors} scope={@scope} />
            <.action>joined the space</.action>
          <% :renamed -> %>
            <.actors identities={@entry.actors} scope={@scope} />
            <.action>renamed {@entry.before} to</.action>
            <.target path={@path} label={@entry.after} />
          <% kind -> %>
            <.actors identities={@entry.actors} scope={@scope} />
            <.action>{verb(kind)}</.action>
            <.target path={@path} label={@label} />
        <% end %>
      </div>
      <time datetime={DateTime.to_iso8601(@entry.at)} class="ml-auto text-xs opacity-70">
        {@entry.at |> Time.relative()}
      </time>
    </div>
    """
  end

  defp icon_name(%Topic{}), do: "hero-tag-micro"
  defp icon_name(%Page{}), do: "hero-book-open-micro"
  defp icon_name(%Membership{}), do: "hero-user-micro"
  defp icon_name(%Item{}), do: "hero-paper-clip-micro"
  defp icon_name(_target), do: "hero-question-mark-circle-micro"

  slot :inner_block, required: true

  defp action(assigns) do
    ~H"""
    <span class="opacity-70">{render_slot(@inner_block)}</span>
    """
  end

  attr :identities, :list, required: true
  attr :scope, :map, required: true

  defp actors(assigns) do
    ~H"""
    <span :if={@identities == []} class="font-semibold">A member</span>
    <span :if={@identities != []} class="font-semibold" phx-no-format>
      <% count = length(@identities) %>
      <%= for {identity, index} <- Enum.with_index(@identities) do %>{actor_separator(index, count)}<.link
        navigate={Path.to(@scope, identity)}
        class="clickable"
      >{MemberProfile.label(identity)}</.link><% end %>
    </span>
    """
  end

  defp actor_separator(0, _count), do: ""
  defp actor_separator(index, count) when index == count - 1, do: " and "
  defp actor_separator(_index, _count), do: ", "

  attr :path, :string, default: nil
  attr :label, :string, required: true

  defp target(assigns) do
    ~H"""
    <span class="font-semibold">
      <.link :if={@path} navigate={@path} class="clickable">{@label}</.link>
      <span :if={!@path}>{@label}</span>
    </span>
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
