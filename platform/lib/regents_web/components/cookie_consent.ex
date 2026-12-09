defmodule RegentsWeb.Components.CookieConsent do
  @moduledoc """
  Non-blocking bottom-right cookie consent card.

  Rendered hidden when the visitor has already saved a choice (`accepted` or
  `rejected`) so returning visits never flash, while remaining re-openable from
  the footer's Cookies link.
  """

  use Phoenix.Component

  attr :consent, :string, default: nil
  attr :privacy_path, :string, default: "/privacy"

  def banner(assigns) do
    ~H"""
    <aside
      id="cookie-consent-modal"
      class="cookie-consent"
      role="dialog"
      aria-modal="false"
      aria-labelledby="cookie-consent-title"
      aria-describedby="cookie-consent-desc"
      data-cookie-consent-modal
      data-cookie-consent-state={@consent || "undecided"}
      hidden={not is_nil(@consent)}
    >
      <div class="cookie-consent__head">
        <Regent.Icons.icon name="shield" class="cookie-consent__icon" />
        <h2 id="cookie-consent-title" class="cookie-consent__title">Cookies &amp; preferences</h2>
      </div>
      <p id="cookie-consent-desc" class="cookie-consent__body">
        Essential cookies keep sign-in and security working. Optional cookies remember sidebar and
        theme settings and measure visits. <a href={@privacy_path}>Privacy policy</a>
      </p>
      <div class="cookie-consent__actions">
        <button
          type="button"
          class="rg-button rg-button--secondary rg-button--no-arrow"
          data-cookie-consent-action="rejected"
        >
          Reject
        </button>
        <button
          type="button"
          class="rg-button rg-button--primary rg-button--no-arrow"
          data-cookie-consent-action="accepted"
        >
          Accept
        </button>
      </div>
    </aside>
    """
  end
end
