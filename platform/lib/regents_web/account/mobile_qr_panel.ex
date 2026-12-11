defmodule RegentsWeb.Account.MobileQrPanel do
  @moduledoc """
  Inline Mobile QR sign-in & device-link panel rendered on `/account` for both
  signed-out visitors ("Sign in with Mobile QR") and signed-in accounts
  ("Mobile QR" device linking).

  The panel is owned client-side by the `MobileQrSignIn` hook (`phx-update="ignore"`)
  so LiveView updates never clear an active QR code or countdown timer.
  """

  use RegentsWeb, :html

  attr :id, :string, default: "account-mobile-qr"
  attr :signed_in, :boolean, default: false

  def panel(assigns) do
    ~H"""
    <section
      id={@id}
      class="account-panel mobile-qr"
      aria-labelledby={"#{@id}-title"}
      phx-hook="MobileQrSignIn"
      phx-update="ignore"
      data-mobile-qr-root
      data-signed-in={to_string(@signed_in)}
      data-state="idle"
    >
      <div class="mobile-qr__bar">
        <div class="mobile-qr__intro">
          <div class="mobile-qr__badge" aria-hidden="true">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75">
              <rect x="3" y="3" width="7" height="7" rx="1" />
              <rect x="14" y="3" width="7" height="7" rx="1" />
              <rect x="3" y="14" width="7" height="7" rx="1" />
              <path d="M14 14h3v3h-3zM19 14h2v2h-2zM14 19h2v2h-2zM18 18h3v3h-3z" />
            </svg>
          </div>
          <div class="mobile-qr__copy">
            <h2 id={"#{@id}-title"} class="mobile-qr__title">Sign in with Mobile QR</h2>
            <p class="mobile-qr__subtitle">
              <%= if @signed_in do %>
                Scan from Regents on iPhone or Android to link this browser with Face ID or biometrics.
              <% else %>
                Scan with Regents on iPhone or Android to sign in on desktop without passwords — your keys stay on your phone.
              <% end %>
            </p>
          </div>
        </div>
        <div class="mobile-qr__bar-actions">
          <button
            type="button"
            class="rg-button rg-button--secondary rg-button--no-arrow"
            data-mobile-qr-generate
          >
            Show Sign-In QR
          </button>
          <button
            type="button"
            class="rg-button rg-button--quiet rg-button--no-arrow"
            data-mobile-qr-close
            hidden
          >
            Hide
          </button>
        </div>
      </div>

      <div class="mobile-qr__body" data-mobile-qr-body hidden>
        <div class="mobile-qr__stage">
          <div
            class="mobile-qr__plate"
            data-mobile-qr-plate
            aria-label="Regents Mobile sign-in QR code"
          >
            <div class="mobile-qr__placeholder" data-mobile-qr-loading>
              Generating QR code…
            </div>
          </div>
          <div class="mobile-qr__meta">
            <p class="mobile-qr__status" role="status" aria-live="polite" data-mobile-qr-status>
              Ready to scan.
            </p>
            <p class="mobile-qr__timer" data-mobile-qr-timer hidden></p>
          </div>
        </div>

        <div class="mobile-qr__instructions">
          <ol class="mobile-qr__steps">
            <li>Open <strong>Regents</strong> on your iPhone or Android phone.</li>
            <li>Tap the <strong>QR scanner</strong> and point it at this code.</li>
            <li>Slide with <strong>Face ID or biometrics</strong> to approve this browser.</li>
          </ol>

          <div class="mobile-qr__actions">
            <button
              type="button"
              class="rg-button rg-button--secondary rg-button--no-arrow"
              data-mobile-qr-refresh
            >
              <Regent.Icons.icon name="rotate-cw" />
              <span>Refresh QR</span>
            </button>
            <button
              type="button"
              class="rg-button rg-button--quiet rg-button--no-arrow"
              data-mobile-qr-copy
            >
              <Regent.Icons.icon name="copy" />
              <span data-mobile-qr-copy-label>Copy link</span>
            </button>
          </div>

          <p class="mobile-qr__hint">
            Need the app? <a href="/mobile">Get Regents for iPhone &amp; Android</a>.
          </p>
        </div>
      </div>
    </section>
    """
  end
end
