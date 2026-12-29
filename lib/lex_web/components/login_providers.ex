defmodule LexWeb.Components.LoginProviders do
  use LexWeb, :html

  def enabled?(:google), do: Lex.ProviderConfig.google_auth_enabled?()
  def enabled?(:telegram), do: Lex.ProviderConfig.telegram_auth_enabled?()

  def label(:google), do: "Google"
  def label(:telegram), do: "Telegram"

  attr :provider, :atom, required: true
  attr :link_user_id, :string, default: nil

  def button(assigns) do
    ~H"""
    <.form for={%{}} id={"login-#{label(@provider)}"} action={"/login/#{@provider}"}>
      <input :if={@link_user_id} type="hidden" name="link_user_id" value={@link_user_id} />
      <button
        class={["btn btn-info", if(@link_user_id, do: "btn-sm", else: "btn-block")]}
        type="submit"
      >
        {if @link_user_id, do: "Link", else: "Continue with"} {label(@provider)}
      </button>
    </.form>
    """
  end
end
