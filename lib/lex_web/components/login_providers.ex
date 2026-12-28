defmodule LexWeb.Components.LoginProviders do
  use LexWeb, :html

  def enabled?(:google),
    do: configured?("GOOGLE_CLIENT_ID") and configured?("GOOGLE_CLIENT_SECRET")

  def enabled?(:telegram), do: configured?("TELEGRAM_BOT_TOKEN")
  defp configured?(key), do: System.get_env(key) not in [nil, ""]

  def label(:google), do: "Google"
  def label(:telegram), do: "Telegram"

  attr :provider, :atom, required: true
  attr :link?, :boolean, default: false

  def button(assigns) do
    ~H"""
    <.form for={%{}} id={"login-#{label(@provider)}"} action={"/login/#{@provider}"}>
      <button class={["btn", if(@link?, do: "btn-info btn-sm", else: "btn-block")]} type="submit">
        {if @link?, do: "Link", else: "Continue with"} {label(@provider)}
      </button>
    </.form>
    """
  end
end
