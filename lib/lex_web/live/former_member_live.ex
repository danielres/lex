defmodule LexWeb.FormerMemberLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Accounts.FormerMember
  alias Lex.Accounts.MemberProfile
  alias Lex.Topics.Tagging
  alias LexWeb.Components.Avatar
  alias LexWeb.Live.Tagging.ProfileTaggings
  alias LexWeb.UI

  delegate(:ui, UI)

  @impl true
  def mount(%{"number" => value}, session, socket) do
    scope = socket.assigns.scope
    socket = socket |> delegate_mount(%{"number" => value}, session)

    profile =
      case scope |> FormerMember.find_by_number(value) do
        {:ok, profile} -> profile
        {:error, %Ash.Error.Invalid{}} -> nil
        {:error, error} -> raise error
      end

    former_profile = scope |> load_former_profile(profile)

    socket =
      socket
      |> assign(:former_number, profile && profile.former_number)
      |> assign(:former_profile, former_profile)

    {:ok, socket}
  end

  defp load_former_profile(scope, profile) do
    if membership = scope |> FormerMember.get_membership(profile) do
      {:ok, taggings} = scope |> Tagging.profile(membership, %{by: :alpha, direction: :asc})
      %{membership: membership, taggings: taggings}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app active="members" flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head>
          <:title>
            {if @former_number,
              do: MemberProfile.label(%{former_number: @former_number}),
              else: "Profile unavailable"}
          </:title>
        </Layouts.page_head>
      </:page_head>

      <div :if={@former_number} class="space-y-8" data-testid="former-member">
        <div class="space-y-4">
          <Avatar.neutral size="xl" />
          <p class="text-sm">This member is no longer active.</p>
        </div>

        <.former_profile
          :if={@former_profile}
          former_profile={@former_profile}
          scope={@scope}
        />
      </div>
    </Layouts.app>
    """
  end

  attr :former_profile, :map, required: true
  attr :scope, Lex.Scope, required: true

  defp former_profile(assigns) do
    ~H"""
    <section
      class={[
        "bg-accent/20",
        "border border-accent",
        "rounded",
        "space-y-4",
        "opacity-80",
        "relative"
      ]}
      data-testid="former-member-profile"
    >
      <h2 class={[
        "bg-accent px-1",
        "absolute top-0 right-0",
        "text-accent-content",
        "uppercase text-xs tracking-wide"
      ]}>
        Only visible to space owner
      </h2>

      <div class={[
        "p-2",
        "space-y-4"
      ]}>
        <div class="flex gap-2 items-center">
          <Avatar.render for={@former_profile.membership} size="lg" />
          <div class="text-sm font-bold">{@former_profile.membership.display_name}</div>
        </div>

        <ProfileTaggings.render
          taggings={@former_profile.taggings}
          scope={@scope}
        />
      </div>
    </section>
    """
  end
end
