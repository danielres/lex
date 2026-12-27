defmodule LexWeb.SignInLive do
  use LexWeb, :live_view

  def mount(_, _, socket) do
    providers =
      for {provider, key} <- [{"Google", "GOOGLE_CLIENT_ID"}, {"Telegram", "TELEGRAM_BOT_TOKEN"}],
          System.get_env(key) not in [nil, ""],
          provider != "Google" or System.get_env("GOOGLE_CLIENT_SECRET") not in [nil, ""],
          do: provider

    {:ok,
     assign(socket,
       providers: providers,
       form: to_form(%{}, as: :login),
       dev?: AshAuthenticationDevUsers.enabled?()
     )}
  end

  def render(assigns) do
    ~H"""
    <main class="mx-auto max-w-sm space-y-4 py-20">
      <h1 class="text-xl font-semibold">
        {if @current_user, do: "Link an account", else: "Sign in"}
      </h1>
      <.form
        :for={provider <- @providers}
        for={@form}
        id={"login-#{provider}"}
        action={"/login/" <> String.downcase(provider)}
      >
        <button class="btn btn-block" type="submit">{if @current_user,
          do: "Link",
          else: "Continue with"} {provider}</button>
      </.form>
      <p :if={@providers == [] and !@dev?}>Sign-in is currently unavailable.</p>
      <.link :if={@dev?} href="/dev/auth/sign-in" class="link">Development users</.link>
      <.link :if={@current_user} navigate="/" class="link">Back to spaces</.link>
    </main>
    """
  end
end
